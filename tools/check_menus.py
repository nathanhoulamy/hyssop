#!/usr/bin/env python3
"""Lists and uses the menus of the real window, which is not shown, and brings its tabs back after the end: python3 -I tools/check_menus.py FILE.pdf, with HYSSOP=PROGRAM for
another one than build/hyssop, and --list to see all of them in each situation. FILE is a document with "some words"
in many lines of its first page, some pages more and no annotations, as `check.sh` makes it; it is only read. The last line says how it ended."""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

shows = "--list" in sys.argv
files = [a for a in sys.argv[1:] if a != "--list"]
if len(files) != 1:
    sys.exit(__doc__)
hyssop = os.environ.get("HYSSOP", str(Path(__file__).resolve().parent.parent / "build/hyssop"))
domain = f"org.hyssop.check.menu{os.getpid()}"
work = tempfile.TemporaryDirectory()
folder = Path(work.name).resolve() / "a folder"
(folder / "other").mkdir(parents=True)
one, two, same = folder / "one.pdf", folder / "two.pdf", folder / "other/one.pdf"
for path in (one, two, same):
    shutil.copyfile(files[0], path)
(folder / "hyssop").mkdir()
keys_file = folder / "hyssop/keys"
LIST = chr(0xE100)
wrong = 0


def cmd(key):
    return chr(0xE000 + ord(key))


def check(name, good, told=""):
    global wrong
    wrong += not good
    print(f"{'right' if good else 'WRONG'}: {name}{'' if good else ': ' + str(told)}", flush=True)


def line(keys, documents, **more):
    env = {**os.environ, "HYSSOP_DEFAULTS": domain, "XDG_CONFIG_HOME": str(folder), "HYSSOP_CHECK_SIZE": "{600,500}", **more}
    return {"args": [hyssop, "--keys", ":".join(map(str, documents)), f"{work.name}/last.png", keys], "env": env, "text": True, "stdin": subprocess.DEVNULL, "cwd": folder}


def type_keys(keys, *documents, **more):
    run = subprocess.run(**line(keys, documents, **more), capture_output=True, timeout=120)
    if run.returncode != 0:
        raise RuntimeError(f"hyssop ended with {run.returncode}: {run.stderr[-300:]}")
    return run.stderr


def forget(stops, tabs=False):
    """Default settings, whether documents open where they were closed, and whether tabs come back."""
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    if not tabs:
        subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)
    if not stops:
        subprocess.run(["defaults", "write", domain, "opensWhereStopped", "0"], check=True)


class Menu(dict):
    """What a list says of each item of ours: title -> (menu, number, key with Cmd, key beside it, whether it can be chosen, whether it is on)."""

    def __init__(self, said):
        self.lines = re.findall(r"^menu (.*?): (.*)$", said, re.M)
        for menu, line in self.lines:
            if line == "-":
                continue
            number, title, key, own, state = line.split("|")
            # the system has some with numbers of their own
            if 0 < int(number) < 100 and "Writing" not in menu:
                self[title] = (menu, int(number), key, own, "grey" not in state, "on" in state)

    def can(self):
        return [t for t, item in self.items() if item[4]]

    def on(self):
        return [t for t, item in self.items() if item[5]]


def seen(said):
    """The tabs after the last key, with a star at the one that is seen, or what a window with one document is called."""
    row = re.findall(r"tabs: (.*?)(?:; says: .*)? \(after", said)
    return (row or re.findall(r"^menu Window: \d+\|(.*?)\|", said, re.M) or [""])[-1]


def check_tabs():
    """What a window that starts brings back. A run ends as if its window was closed."""
    forget(True, tabs=True)
    odd = folder / 'other/ü "q" \\ %s, 🌿.pdf'
    for path in (odd, two):
        shutil.copyfile(files[0], path)
    type_keys("gtG", one, odd, two)
    said = type_keys("k")
    check("the tabs come back in their order, with the same one in front where it was", seen(said) == 'one *ü "q" \\ %s, 🌿 two' and int(re.findall(r"page (\d+)", said)[-1]) > 1, said)
    odd.unlink()
    check("without a file that is gone", seen(type_keys("k")) == "*one two")
    check("a document that Hyssop is started with comes beside them, and is seen", seen(type_keys("k", same)) == f"one *{same.stem} two")
    check("and is not there twice", seen(type_keys("k", two)) == f"one {same.stem} *two")
    subprocess.run(["defaults", "write", domain, "opening", "window"], check=True)
    type_keys("k", two)
    check("it has a window of its own if the reader wants that", seen(type_keys(LIST)) == "two.pdf")
    forget(True, tabs=True)
    type_keys("gt" + cmd("t"), one, two)
    check("an empty tab does not come back", seen(type_keys("k")) == "one *two")
    recent = [line for where, line in Menu(type_keys(LIST)).lines if where == "File/Open Recent"]
    said = type_keys(chr(0xE100 + 200 + len(recent) - 1) + LIST)
    check("Clear Menu does not touch them", "File/Open Recent: 0|Clear Menu|||grey" in said and seen(type_keys("k")) == "one *two", said)
    for name, keys, left in [(":q", "gt:q\r" + LIST, "one.pdf"), ("Cmd-W on the last one", cmd("w") * 2 + "kk", "Hyssop")]:
        forget(True, tabs=True)
        type_keys(keys, one, two)
        check(f"what was closed stays closed, by {name}", seen(type_keys(LIST)) == left)
    # the second document has changes, and the first is seen
    for name, answer, front in [("quitting without saving", cmd("d"), "*one two"), ("cancelling that", "\x1b", "one *two")]:
        forget(True, tabs=True)
        type_keys("gtwvesgT" + cmd("q") + answer + "k", one, two)
        check(f"all are there after {name}", seen(type_keys("k")) == front)

    forget(True, tabs=True)
    # it goes on for some seconds, unless it is ended before
    first = subprocess.Popen(**line("Ggt" + "k" * 80, (one, two)), stderr=subprocess.PIPE)
    try:
        while "*two" not in first.stderr.readline():
            pass
        check("a second window does not bring back the tabs of the first", seen(type_keys(LIST)) == "Hyssop")
        type_keys("k" + cmd("w") + "k", same)
    finally:
        first.kill()
        first.communicate()
    said = type_keys("kgTk")
    check("those of a window that was killed come back, and not those of one that closed before", "tabs: one *two" in said, said)
    check("and at the page where the reader was", int(re.findall(r"page (\d+)", said)[-1]) > 1, said)
    subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)
    check("nothing comes back if that is turned off", seen(type_keys(LIST)) == "Hyssop")


numbers = {}


def choose(title):
    return chr(0xE100 + numbers[title])


def situation(name, keys, *documents, can, on):
    """`can` are the items that can be chosen beside those that always can."""
    menu = Menu(type_keys(keys + LIST, *documents))
    if shows:
        print(f"\n== {name}")
        for where, line in menu.lines:
            number, title, key, own, state = line.split("|") if line != "-" else ("", "----", "", "", "")
            print(f"{where:18} {title:26} {key or own:8} {state}")
    always = ["New Tab", "Open…", "Open Recent", "Close Tab", "Close Window", "Minimize", "Zoom", "Keyboard Shortcuts", "Command-Line Tool…"]
    # whether there is something to paste is up to the clipboard of the person
    lacks, more = set(always + can) - set(menu.can()) - {"Paste"}, set(menu.can()) - set(always + can)
    check(f"the menus of {name}", not lacks and not more and menu.on() == on, f"grey: {sorted(lacks)}, not grey: {sorted(more)}, on: {menu.on()}")
    return menu


SEEN = ["Check for Updates…", "System", "Light", "Dark", "Top", "Bottom", "Left", "Right"]
FILE = ["Save a Copy…", "Print…", "Show in Finder"]
TURN = ["Next Page", "Previous Page", "First Page", "Last Page", "Go to Page…"]
READ = [*FILE, *SEEN, *TURN, "Find…", "Zoom In", "Zoom Out", "Original Colors", "Present", "Table of Contents", "All Highlights and Notes", "Add Note"]
COLOURS = ["Yellow", "Green", "Blue", "Purple", "Pink"]
TEXT = ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All"]
USUAL = ["System", "Top"]

try:
    forget(False)
    # its field has the keys
    menu = situation("an empty window", "", can=[*SEEN, *TEXT], on=USUAL)
    numbers = {title: item[1] for title, item in menu.items()}
    titles = [(where, line.split("|")[1]) for where, line in menu.lines if line != "-" and 0 < int(line.split("|")[0]) < 100 and "Writing" not in where]
    check("each of ours is there once, and the keys with Cmd too", len(titles) == len(set(t for _, t in titles)) == max(numbers.values()), titles)
    lines = [(where, line) for where, line in menu.lines]
    check("no two lines follow each other", all(a != b or a[1] != "-" for a, b in zip(lines, lines[1:])) and lines[0][1] != "-", "")
    keys = [item[2] for item in menu.values() if item[2]]
    check("no two of ours have one key", len(keys) == len(set(keys)), keys)
    situation("a document", "", one, can=READ, on=USUAL)
    situation("two tabs, after a jump", "G", one, two, can=[*READ, "Next Tab", "Previous Tab", "Back"], on=USUAL)
    situation("a selection", "wve", one, can=[*READ, "Copy", *COLOURS], on=USUAL)
    situation("a highlight at the cursor", "wve3s", one, can=[*READ, "Save", "Undo", *COLOURS, "Edit Note", "Delete"], on=["Blue", *USUAL])
    situation("a field", "/", one, can=[*FILE, *SEEN, *TEXT], on=USUAL)
    situation("a note that is written", "wa", one, can=[*FILE, *SEEN, "Save", "Zoom In", "Zoom Out", "Paste", "Select All"], on=USUAL)
    talk = situation("a talk", "gp", one, two, can=[*FILE, *TURN, "Next Tab", "Previous Tab", "End Presentation"], on=["System", "Top"])
    menu = Menu(type_keys("wves" + cmd("w") + LIST, one))
    check("while there is a question, there is only Close Tab", [t for t in menu.can() if t not in ("Open Recent", "Minimize", "Zoom")] == ["Close Tab"], menu.can())

    menu = Menu(type_keys(LIST, one))
    check("the keys are shown", [menu[t][3] for t in ("Next Page", "Go to Page…", "Purple", "Back", "Present", "Original Colors")] == ["Ctrl-f", ":12", "4s", "Ctrl-o", "gp", "F8"], menu)
    check("those of a talk are its own", talk["Next Page"][3] == "l" and talk["Find…"][3] == "" and talk["End Presentation"][3] == "gp", talk)
    keys_file.write_text("map <C-n> page-down\nunmap <C-f>\nunmap <PageDown>\nunmap gh\n")
    menu = Menu(type_keys(LIST, one))
    check("and those of the reader's own are", (menu["Next Page"][3], menu["All Highlights and Notes"][3]) == ("Ctrl-n", ""), menu)
    keys_file.unlink()

    said = type_keys(choose("Last Page") + choose("Back"), one)
    check("Last Page and Back go there and back", re.findall(r"page (\d+)", said)[0] != "1" and re.findall(r"page (\d+)", said)[-1] == "1", said)
    said = type_keys(choose("Next Page") + "wve" + choose("Green") + choose("Undo") + choose("Redo") + LIST, one)
    check("a colour, Undo and Redo", Menu(said).on() == ["Green", *USUAL], said)
    said = type_keys(choose("Find Next") + choose("Show in Finder"), one)
    check("a grey item does nothing, and the Finder is told the file", "that item is grey: Find Next" in said and "the Finder shows one.pdf" in said, said)
    said = type_keys(choose("Present") + choose("Next Page") + choose("Present") + LIST, one)
    check("Present begins and ends", "Present" in Menu(said), said)
    type_keys(choose("Dark") + choose("Left"), one)
    said = type_keys(LIST, one)
    check("Appearance and Tab Bar Position are kept, and what is on moves with them", Menu(said).on() == ["Dark", "Left"], said)
    forget(False)
    type_keys("G", one)
    said = type_keys("\r" + LIST)
    check("documents are remembered without going on where they were left", "|one.pdf|" in said.rsplit("menu Window", 1)[1] and re.findall(r"page (\d+)", said)[-1] == "1", said)
    forget(False)

    said = type_keys(cmd("f") + "some words\r" + cmd("g") * 2 + cmd("G"), one)
    check("Cmd-F opens the field, and Cmd-G and Shift-Cmd-G go from match to match", re.findall(r"^(?:13|57\d+) -> .*?: (\d+) of", said, re.M) == ["1", "2", "3", "2"], said)
    said = type_keys("wves" + cmd("z") + LIST + cmd("Z") + LIST, one)
    first, last = said.split("menu Hyssop: 0|Settings", 2)[1:]
    check("Cmd-Z and Shift-Cmd-Z while reading", "|Redo|⇧⌘Z||\n" in first and "|Undo|⌘Z||grey" in first and "|Undo|⌘Z||\n" in last, said)
    said = type_keys("wves" + cmd("s") + "gg" + LIST, two)
    check("Cmd-S saves", two.stat().st_size > one.stat().st_size, said)
    said = type_keys(cmd("/") + cmd("c"), one)
    check("Cmd-/ and a key of a grey item are no harm", said.count("->") == 2, said)
    two.unlink()
    shutil.copyfile(files[0], two)

    forget(True)
    for path in (one, two, same):
        type_keys("G", path)
    recent = [line.split("|")[1] for where, line in Menu(type_keys(LIST)).lines if where == "File/Open Recent" and line != "-"]
    check("Open Recent has what was closed, and tells two of one name apart", sorted(recent[:-1]) == ["one.pdf (a folder)", "one.pdf (other)", "two.pdf"] and recent[-1] == "Clear Menu", recent)
    two.unlink()
    said = type_keys(LIST + chr(0xE100 + 200) + LIST)
    recent = [line.split("|")[1] for where, line in Menu(said).lines if where == "File/Open Recent" and line != "-"]
    check("a file that is gone is not there, and one that is opens", "two.pdf" not in recent and re.search(r"\|(one.pdf)\|", said.rsplit("menu Window", 1)[1]), said)
    said = type_keys("\r" + LIST)
    check("a new tab has what was closed last", re.search(r"\|(one.pdf)\|", said.rsplit("menu Window", 1)[1]), said)
    said = type_keys(chr(0xE100 + 203) + "\r" + LIST)
    check("and nothing once that is cleared", re.search(r"\|(Hyssop)\|", said.rsplit("menu Window", 1)[1]), said)
    check("Clear Menu clears it", re.search(r"File/Open Recent: 0\|Clear Menu\|\|\|grey", said) and "File/Open Recent: 0|one" not in said, said)
    # Return is for Continue and Escape for Not Now, and only then does Return open the first of the list
    access = {"HYSSOP_CHECK_ACCESS": "1", "HYSSOP_CHECK_LIST": "/a/first.pdf"}
    opened = [len(re.findall("says: File not found: /a/first.pdf", type_keys(keys, one, **access))) for keys in ("gf\x1b\r", "gf\r", "gf\r")]
    check("gf tells of access until the reader goes on from that", opened == [1, 0, 1], opened)

    # only the list of all documents tells of access, where Return is for Continue
    subprocess.run(["defaults", "delete", domain, "accessExplained"], capture_output=True)
    opened = [len(re.findall("says: File not found: /a/first.pdf", type_keys(keys, **access))) for keys in ("first\r", "first\u21e5\r", "first\u21e5\u21e5\r")]
    check("Tab goes from the recent documents to all, and back, with what was typed", opened == [1, 0, 1], opened)

    # macOS asks for half a minute: meanwhile there are the recent ones, and the end
    subprocess.run(["defaults", "delete", domain, "accessExplained"], capture_output=True)
    type_keys("G", one)
    slow, began = {"HYSSOP_CHECK_ACCESS": "30", "HYSSOP_CHECK_LIST": "/a/first.pdf"}, time.time()
    said = type_keys("\u21e5\r\u21e5\r", **slow)
    check("the recent documents are there while macOS asks, and it quits then", "File not found: /a/first.pdf" in said and time.time() - began < 15, (time.time() - began, said))

    said = type_keys("k", one)
    check("and keeps where the reader stopped", int(re.search(r"page (\d+)", said)[1]) > 1, said)
    check_tabs()
finally:
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    (Path.home() / f"Library/Preferences/{domain}.plist").unlink(missing_ok=True)
print("all is right" if wrong == 0 else f"{wrong} checks went WRONG")
sys.exit(wrong > 0)
