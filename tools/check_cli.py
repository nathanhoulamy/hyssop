#!/usr/bin/env python3
"""Runs the command line of Hyssop and checks its answers, exit statuses and JSON.

    python3 tools/check_cli.py [build/hyssop]

It works in an application, a folder and a domain of settings of its own, and leaves nothing behind. No window is shown:
what `hyssop open` starts here is a small program without any, which writes down what it was asked to open.
"""
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
OPENED = """
#import <AppKit/AppKit.h>
@interface Opened : NSObject <NSApplicationDelegate>
@end
@implementation Opened
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    NSString *file = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"opened"];
    [[[urls valueForKey:@"path"] componentsJoinedByString:@"\\n"] writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [app terminate:nil];
}
@end
int main(void) {
    @autoreleasepool {
        Opened *delegate = [Opened new];
        NSApplication.sharedApplication.delegate = delegate;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(1); });
        [NSApp run];
    }
}
"""
ICEBERG = "paper = #161821\ntext = #c6c8d1\naccent = #84a0c6\n"

checks = failures = 0


def expect(what, good, seen=""):
    global checks, failures
    checks += 1
    if not good:
        failures += 1
        print(f"FAILED {what}\n    {str(seen).strip()[:1500]}")


class Line:
    """`hyssop` in a place of its own."""

    def __init__(self, work, program):
        self.work = work
        self.app = f"{work}/Hyssop.app"
        self.domain = f"org.hyssop.check.cli{os.getpid()}"
        self.program = f"{self.app}/Contents/MacOS/hyssop"
        self.home = f"{work}/home"
        self.config = f"{work}/config/hyssop"
        self.keys = f"{self.config}/keys"
        self.themes = f"{self.config}/themes"
        os.makedirs(os.path.dirname(self.program))
        os.makedirs(f"{self.app}/Contents/Resources/icons")
        os.makedirs(self.home)
        shutil.copy(program, self.program)
        for icon in os.listdir(f"{ROOT}/assets/icons"):
            if icon.endswith(".png"):
                shutil.copy(f"{ROOT}/assets/icons/{icon}", f"{self.app}/Contents/Resources/icons")
        with open(f"{self.app}/Contents/Info.plist", "wb") as f:
            plistlib.dump({"CFBundleIdentifier": self.domain, "CFBundleExecutable": "opened", "CFBundlePackageType": "APPL", "LSBackgroundOnly": True,
                           "CFBundleDocumentTypes": [{"CFBundleTypeRole": "Viewer", "LSHandlerRank": "None", "LSItemContentTypes": ["com.adobe.pdf"]}]}, f)
        subprocess.run(["clang", "-fobjc-arc", "-x", "objective-c", "-", "-framework", "AppKit", "-o", f"{self.app}/Contents/MacOS/opened"], input=OPENED, text=True, check=True)
        self.env = {"PATH": f"{work}/bin:/usr/bin:/bin", "HOME": self.home, "XDG_CONFIG_HOME": f"{work}/config", "HYSSOP_DEFAULTS": self.domain}

    def close(self):
        subprocess.run([REGISTER, "-u", self.app], capture_output=True)
        subprocess.run(["defaults", "delete", self.domain], capture_output=True)
        plist = os.path.expanduser(f"~/Library/Preferences/{self.domain}.plist")
        if os.path.exists(plist):
            os.remove(plist)

    def run(self, words, status=0, has="", problem="", program=None):
        """The standard output of one line, whose exit status and texts are checked."""
        words = shlex.split(words) if isinstance(words, str) else words
        r = subprocess.run([program or self.program] + words, env=self.env, cwd=self.work, capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
        line = shlex.join(["hyssop"] + words)
        expect(f"{line}: exit status {status}", r.returncode == status, f"{r.returncode}\n{r.stdout}{r.stderr}")
        expect(f"{line}: says {has!r}", has in r.stdout, r.stdout + r.stderr)
        expect(f"{line}: complains {problem!r}", problem in r.stderr and bool(r.stderr) == (status == 2 or bool(problem)), r.stderr)
        expect(f"{line}: no colours, and an end of line", "\x1b" not in r.stdout + r.stderr and (not r.stdout or r.stdout.endswith("\n")), repr(r.stdout[-80:]))
        return r.stdout

    def json(self, words, status=0):
        out = self.run(words + " --json", status)
        try:
            return json.loads(out)
        except ValueError:
            expect(f"hyssop {words} --json: JSON", False, out)
            return {}

    def state(self):
        """All that the commands can change, read without them."""
        files = {}
        for folder, _, names in os.walk(self.work + "/config"):
            for name in names:
                with open(os.path.join(folder, name), "rb") as f:
                    files[os.path.join(folder, name)] = f.read()
        stored = subprocess.run(["defaults", "export", self.domain, "-"], capture_output=True).stdout
        return files, plistlib.loads(stored) if stored else {}

    def stored(self, name):
        return str(self.state()[1].get(name, ""))


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def read(path):
    with open(path) as f:
        return f.read()


def check_help(h):
    text = h.run("--help", has="hyssop guide")
    for same in ["help", "-h", ""]:
        expect(f"hyssop {same}: the same help", h.run(same) == text)
    lines = re.findall(r"^    hyssop (.+?)  ", text.split("Examples:")[0], re.M)
    commands = [" ".join(w for w in line.split() if w == w.lower() and not w.startswith("[")) for line in lines]
    commands = [c for c in commands if c]
    expect("the help has all commands", len(commands) == 9, commands)
    write(f"{h.work}/paper.pdf", "%PDF-1.4\n")
    write(f"{h.work}/book.pdf", "%PDF-1.4\n")
    for command in commands:
        own = h.run(command + " --help", has="Examples:")
        expect(f"hyssop help {command}: the same", h.run("help " + command) == own)
        examples = re.findall(r"^    (hyssop .+?)  +\S.*$", own.split("Examples:")[1], re.M)
        expect(f"{command}: two examples", len(examples) == 2, examples)
        for example in examples:
            words = shlex.split(example.split(" > ")[0])[1:]
            if words[0] not in ("open", "install-cli"):
                h.run(words)
                if "--json" in own and "--json" not in words:
                    h.json(shlex.join(words))
        h.run(command + " --wrong", 2, problem="--wrong")
    h.run("settings reset --all")
    h.run("--version", has="hyssop 0.")
    h.run("guide --skill", has="hyssop guide")


def check_misuse(h):
    before = h.state()
    for words, problem in [("setings", "Did you mean settings?"), ("settings sett closing save", "Did you mean set?"), ("settings set closng save", "Did you mean closing?"),
                           ("settings set closing sav", "Did you mean save?"), ("settings set dark-theme Nrod", "Did you mean Nord?"), ("settings set icon bon", "Did you mean bone?"),
                           ("settings set page-gap 101", "a whole number from 0 to 100"), ("settings set page-gap -1", "from 0 to 100"), ("settings set page-gap 12.5", "from 0 to 100"), ("settings set page-gap wide", "from 0 to 100"),
                           ("keys half-page-dwn", "Did you mean half-page-down?"), ("settings set closing", "VALUE"), ("settings reset", "--all"), ("check extra", "no arguments"), ("open", "FILE")]:
        h.run(words, 2, problem=problem)
    h.run("open nothing.pdf", 1, problem="nothing.pdf")
    h.run("nothing.pdf", 1, problem="nothing.pdf")
    expect("a wrong line changes nothing", h.state() == before)


def check_settings(h):
    rows = h.json("settings")
    for row in rows:
        key, usual = row["key"], row["default"]
        expect(f"{key}: the default at first", row["value"] == usual, row)
        for value in row["values"]:
            if value != usual:
                h.run(["settings", "set", key, value], has=f"{key}: {usual} -> {value}\n")
                expect(f"{key} {value}: read again", h.run(f"settings get {key}") == value + "\n")
                expect(f"{key} {value}: as JSON", h.json(f"settings set {key} {shlex.quote(value)}")[0]["value"] == value)
                h.run(f"settings reset {key}", has=f"{key}: {value} -> {usual}\n")
    gap = next(row for row in rows if row["key"] == "page-gap")
    expect("a number tells its range", (gap["value"], gap["values"], gap["least"], gap["most"]) == ("12", [], 0, 100) and "A whole number from 0 to 100 (default: 12)" in h.run("settings"), gap)
    h.run("settings set page-gap 30", has="page-gap: 12 -> 30\n")
    expect("a number is read again", h.json("settings get page-gap")["value"] == h.stored("pageGap") == "30")
    h.run("settings set page-gap 0", has="page-gap: 30 -> 0\n")
    h.run("settings set page-gap 100", has="page-gap: 0 -> 100\n")
    h.run("settings reset page-gap", has="page-gap: 100 -> 12\n")
    h.run("settings set closing SAVE")
    expect("a value is stored as the window stores it", h.stored("closing") == "save", h.state()[1])
    h.run("settings set dark-theme rose\\ pine", has="Rosé Pine")
    h.run("settings set appearance light")
    h.run("settings set dark-theme Nord", has="settings set appearance system")
    h.run("settings set light-theme Gruvbox")
    expect("nothing is said of a theme that is seen", h.run("settings set light-theme Flexoki") == "light-theme: Gruvbox -> Flexoki\n")
    subprocess.run(["defaults", "write", h.domain, "closing", "never"], check=True)
    subprocess.run(["defaults", "write", h.domain, "darkTheme", "Gone"], check=True)
    subprocess.run(["defaults", "write", h.domain, "pageGap", "101"], check=True)
    h.run("settings get page-gap", has="12\n")
    faults = h.json("check", 1)["faults"]
    expect("check names the settings", [f["setting"] for f in faults] == ["closing", "dark-theme", "page-gap"], faults)
    h.run("settings reset --all")
    h.run("settings get closing", has="ask")


def check_icon(h):
    own = f"{h.app}/Icon\r"
    h.run("settings set icon bone")
    expect("the application wears the icon", os.path.exists(own))
    os.remove(own)
    h.run("settings set icon bone")
    expect("and once more when it was lost", os.path.exists(own))
    h.run("settings reset icon")
    expect("and takes it off", not os.path.exists(own) and not h.stored("icon"))
    os.chmod(h.app, 0o555)
    h.run("settings set icon bone", has="only shows in the Dock")
    expect("a folder that cannot be written stays as it is", not os.path.exists(own) and h.stored("icon") == "bone")
    os.chmod(h.app, 0o755)
    h.run("settings reset icon")


def check_files(h):
    h.run("check", has="No mistakes found")
    write(f"{h.themes}/Iceberg", ICEBERG)
    h.run("settings set dark-theme Iceberg")
    expect("a file is a theme", "Iceberg" in h.json("settings get light-theme")["values"] and h.json("check")["ok"])
    fits = lambda name: [name in h.json(f"settings get {key}")["fitting"] for key in ("light-theme", "dark-theme")]
    expect("one without headings is light or dark by its paper", fits("Iceberg") == [False, True])
    write(f"{h.themes}/Amber", "accent = #b45309\n[light]\npaper = #fffbeb\ntext = #292524\n[dark]\npaper = #1c1917\ntext = #fde68a\n")
    expect("one with both parts is for both, by one name", fits("Amber") == [True, True] and h.json("settings get dark-theme")["values"].count("Amber") == 1 and h.json("check")["ok"])
    h.run("settings set light-theme amber", has="light-theme: default -> Amber")
    write(f"{h.themes}/Amber", "[light]\npaper = #fffbeb\ntext = #292524\naccent = #b45309\n[drak]\n[dark]\n")
    h.run("check", 1, has=f"{h.themes}/Amber, line 5: unknown heading `[drak]`. Did you mean `[dark]`?\n")
    h.run("settings reset light-theme")
    os.remove(f"{h.themes}/Amber")
    write(f"{h.themes}/Sunset", "paper = #2d1b2e\ntext = #4a3a4b\nbar = red\nacent = #ff8c61\n")
    write(h.keys, "map <Space> page-down\nmap b page-upp\nunmap s\n")
    before = h.state()
    found = h.json("check", 1)
    expect("check names file and line of every fault", not found["ok"] and [(f["file"], f["line"]) for f in found["faults"]] ==
           [(f"{h.themes}/Sunset", 4), (f"{h.themes}/Sunset", 3), (f"{h.themes}/Sunset", 0), (h.keys, 2)], found)
    h.run("check", 1, has=f"{h.themes}/Sunset, line 4: unknown color `acent`. Did you mean `accent`?\n")
    h.run("check", 1, has="too faint")
    h.run("check", 1, has="unknown action page-upp. Did you mean page-up?")
    h.run("settings set dark-theme Sunset", 1, problem="Did you mean `accent`?")
    rows = {r["action"]: r for r in h.json("keys")}
    expect("keys has those of the reader", "<Space>" in rows["page-down"]["keys"] and rows["page-down"]["own"] and rows["highlight"]["keys"] == [] and not rows["undo"]["own"])
    h.run("keys space", has="A page down (page-down), customized")
    h.run("keys ctrl-d", has="half-page-down")
    h.run("keys highlight", has="none")
    h.run("keys s", has="has no action")
    expect("nothing of this writes", h.state() == before)
    for name in ["Sunset", "Iceberg"]:
        os.remove(f"{h.themes}/{name}")
    os.remove(h.keys)
    h.run("settings reset --all")


def check_install(h):
    link = f"{h.work}/bin/hyssop"
    h.run("check", has="Note: the `hyssop` command is not in your PATH")
    h.run("install-cli --folder bin", has=link)
    expect("the command is a link into the application", os.path.realpath(link) == os.path.realpath(h.program))
    h.run("install-cli --folder bin")
    expect("nothing is left to say", h.json("check")["notes"] == [])
    expect("it works through the link", "bone" in h.run("settings get icon --json", program=link))
    os.remove(link)
    write(link, "#!/bin/sh\n")
    h.run("install-cli --folder bin", 1, problem="not a link to hyssop")
    expect("a program of somebody else stays", read(link) == "#!/bin/sh\n")
    os.remove(link)
    os.symlink(f"{h.work}/Gone.app/Contents/MacOS/hyssop", link)
    h.run("check", has="no longer exists")
    h.run("install-cli --folder bin")
    expect("a dead link is made new", os.path.realpath(link) == os.path.realpath(h.program))
    h.run(f"install-cli --folder {h.work}/other", has="not in the current PATH")


def check_open(h):
    opened = f"{h.app}/opened"
    for words, files in [("open paper.pdf", ["paper.pdf"]), ("open paper.pdf book.pdf", ["paper.pdf", "book.pdf"]), ("open book.pdf --page 7", ["book.pdf"])]:
        if os.path.exists(opened):
            os.remove(opened)
        h.run(words)
        for _ in range(100):
            if os.path.exists(opened):
                break
            time.sleep(0.1)
        got = read(opened).splitlines() if os.path.exists(opened) else []
        expect(f"{words}: the application gets them", sorted(map(os.path.basename, got)) == sorted(files), got)
        time.sleep(0.5)
    expect("and the page", h.stored(f"page for {os.path.realpath(h.work)}/book.pdf").startswith("6 "), h.state()[1])
    h.run("open paper.pdf --page 0", 2, problem="The first page is 1")
    h.run("open paper.pdf book.pdf --page 2", 2, problem="only one file")


def main():
    program = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else f"{ROOT}/build/hyssop")
    # the folders of the system for this are behind a link
    work = os.path.realpath(tempfile.mkdtemp())
    h = Line(work, program)
    try:
        for check in [check_install, check_help, check_misuse, check_settings, check_icon, check_files, check_open]:
            failed = failures
            check(h)
            print(f"{'ok' if failures == failed else 'FAILED'} {check.__name__[6:]}")
    finally:
        h.close()
        shutil.rmtree(work)
    print(f"{checks} checks, {failures} failed")
    return failures > 0


if __name__ == "__main__":
    sys.exit(main())
