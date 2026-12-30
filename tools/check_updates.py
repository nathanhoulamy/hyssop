#!/usr/bin/env python3
"""Updates a real application from a server on this Mac, and tries what can go wrong with that: python3 tools/check_updates.py FILE.pdf

FILE is a document with some words, as `check.sh` makes it; it is only read. The program is built once more, so that it asks this server and
not GitHub. The applications, their certificates, the keychain with these and the settings are made for this and deleted at the end.
No window is shown. HYSSOP=PROGRAM is the one as it is released, build/hyssop, of which only its addresses are looked at."""
import http.server
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import trial

if len(sys.argv) != 2:
    sys.exit(__doc__)
IDENTIFIER = f"org.hyssop.check.update{os.getpid()}"
OLD, NEW = "0.1.3", "0.1.4"
IMAGE = f"/{NEW}/Check-{NEW}.dmg"
wrong = 0


def check(name, good, told=""):
    global wrong
    wrong += not good
    print(f"{'right' if good else 'WRONG'}: {name}{'' if good else ': ' + str(told)[-1500:]}", flush=True)


class Answer(http.server.BaseHTTPRequestHandler):
    # what is sent for each path: a status and a body, which is slow or without end if it is made piece by piece
    answers, asked = {}, []

    def do_GET(self):
        self.asked.append((self.path, {k.lower(): v for k, v in self.headers.items()}))
        status, body = self.answers.get(self.path, (404, [b""]))
        self.send_response(status)
        self.end_headers()
        try:
            for part in body:
                self.wfile.write(part)
        except OSError:
            pass

    def log_message(self, *a):
        pass


def release(image=b"", tag=f"v{NEW}"):
    Answer.asked.clear()
    Answer.answers = {"/latest.json": (200, [json.dumps({"tag_name": tag}).encode()]), IMAGE: (200, [image])}


def endless():
    while True:
        yield b" " * 65536


def slowly(body):
    yield body[:1000]
    time.sleep(6)
    yield body[1000:]


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Answer)
threading.Thread(target=server.serve_forever, daemon=True).start()

with tempfile.TemporaryDirectory() as held, trial.Keychain("Hyssop Check", "Somebody") as keys:
    work = Path(held).resolve()
    place, one, two = work / "place", work / "one.pdf", work / "two.pdf"
    place.mkdir()
    app = place / "Check.app"

    def sign(what, name, *more):
        subprocess.run(["codesign", "--force", "--timestamp=none", "--keychain", keys.path, "--sign", name, *more, str(what)], check=True, capture_output=True, timeout=trial.SOON)

    def make(version, signer="Hyssop Check", needs="15.0"):
        """An application of this version, in a folder of its own."""
        made = Path(tempfile.mkdtemp(dir=work)) / "Check.app"
        (made / "Contents/MacOS").mkdir(parents=True)
        shutil.copy(work / "hyssop", made / "Contents/MacOS/hyssop")
        # it is never in the Dock, and `--keys` keeps it from the front; the toolkit opens no window for one with LSBackgroundOnly
        info = {"CFBundleIdentifier": IDENTIFIER, "CFBundleExecutable": "hyssop", "CFBundlePackageType": "APPL", "CFBundleName": "Hyssop", "CFBundleShortVersionString": version,
                "LSUIElement": True, "LSMinimumSystemVersion": needs, "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True}}
        (made / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        sign(made, signer, "--options", "runtime")
        return made

    def image_of(made, signer="Hyssop Check"):
        file = work / "made.dmg"
        subprocess.run(["hdiutil", "create", "-quiet", "-ov", "-volname", "Check", "-fs", "HFS+", "-format", "ULMO", "-srcfolder", str(made.parent), str(file)], check=True)
        sign(file, signer, "--identifier", IDENTIFIER)
        return file.read_bytes()

    def install(made):
        shutil.rmtree(app, ignore_errors=True)
        subprocess.run(["ditto", str(made), str(app)], check=True)

    def line(typed, *documents):
        env = {**os.environ, "HYSSOP_DEFAULTS": IDENTIFIER, "XDG_CONFIG_HOME": str(work / "config"), "HYSSOP_CHECK_SIZE": "{700,600}", "HYSSOP_CHECK_LIST": "/a/first.pdf"}
        return {"args": [str(app / "Contents/MacOS/hyssop"), "--keys", ":".join(map(str, documents)), str(work / "last.png"), typed], "env": env, "text": True, "stdin": subprocess.DEVNULL, "stderr": subprocess.PIPE}

    def use(typed, *documents):
        return subprocess.run(**line(typed, *documents), timeout=180).stderr

    def now():
        """Which version is installed, if all of it is as it was signed."""
        whole = subprocess.run(["codesign", "--verify", "--strict", str(app)], capture_output=True).returncode == 0
        return plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleShortVersionString"] if whole else "broken"

    def asks(said):
        """The title, the text and the buttons of the last dialog."""
        return (re.findall(r"^asks: (.*?) \| (.*?) \| (.*)$", said, re.M) or [("", "", "")])[-1]

    def wait(tenths):
        return chr(0xE200 + tenths)

    def stays(name, said, *told):
        check(name, now() == OLD and "starts:" not in said and all(t in " ".join(asks(said)) for t in told), (now(), said))

    try:
        source = work / "source"
        source.mkdir()
        trial.sources(source, server.server_port, OLD, "Check.app")
        subprocess.run(["blood", "build", "reader.main", "-o", str(work / "hyssop")], cwd=source, check=True, capture_output=True, stdin=subprocess.DEVNULL)
        released = Path(os.environ.get("HYSSOP", trial.ROOT / "build/hyssop")).read_bytes()
        addresses = b"https://api.github.com/repos/nathanhoulamy/hyssop/releases/latest", b"https://github.com/nathanhoulamy/hyssop/releases/download/v%1$@/Hyssop-%1$@.dmg"
        check("the one that is released asks only GitHub", all(a in released for a in addresses) and b"127.0.0.1" not in released)

        old, new = make(OLD), make(NEW)
        good = image_of(new)
        for path in (one, two):
            shutil.copyfile(sys.argv[1], path)
        install(old)
        CHOOSE = chr(0xE100 + int(re.search(r"^menu Hyssop: (\d+)\|Check for Updates…", use(chr(0xE100)), re.M)[1]))
        # choosing it, and the button that installs. Each with the time that it takes
        LOOK, TAKE = CHOOSE + wait(10), CHOOSE + wait(10) + "\r" + wait(60)

        # what is asked, and what the answers mean
        for name, tag in [("the latest version", f"v{OLD}"), ("an older one", "v0.1.2")]:
            release(tag=tag)
            stays(f"up to date with {name}", use(LOOK, one), "You’re up to date.")
        for name, status, body in [("an error", 500, [b""]), ("garbage", 200, [b"\xff\x00{"]), ("another kind of answer", 200, [b'{"tag_name":7}']), ("words instead of a version", 200, [b'{"tag_name":"v9 Call us"}']), ("an answer without end", 200, endless())]:
            release()
            Answer.answers["/latest.json"] = status, body
            stays(f"no check with {name}", use(LOOK + wait(20), one), "Hyssop couldn’t check for updates.", "GitHub isn’t giving an answer")
        release(good)
        stays("a new version is offered", use(LOOK + "\x1b", one), f"Hyssop {NEW} is available.", f"You have {OLD}.", "Install and Restart, Not Now")
        heads = Answer.asked[0][1]
        check("nothing more is asked without the button, nor said about the reader", len(Answer.asked) == 1 and heads["user-agent"] == "Hyssop" and set(heads) <= {"host", "accept", "accept-language", "accept-encoding", "connection", "user-agent"}, Answer.asked)

        # all goes well, also for a copy with an icon that was chosen in the settings
        (app / "Icon\r").write_bytes(b"")
        subprocess.run(["xattr", "-wx", "com.apple.FinderInfo", "00" * 8 + "0400" + "00" * 22, str(app)], check=True)
        subprocess.run(["defaults", "write", IDENTIFIER, "reopensTabs", "0"], check=True)
        EXPLAINS = "asks: Allow Hyssop to find your PDFs?"
        before = use("gf\r", one)
        said = use("G" + TAKE, one, two)
        check("it is installed, the old one is in the Trash, and Hyssop starts again", now() == NEW and "to the Trash: Check.app\n" in said and f"starts: {app}\n" in said, (now(), said))
        said = use(wait(1))
        check("the tabs come back at their pages, though that is turned off, and it says so", "tabs: *one two" in said and int(re.findall(r"page (\d+)", said)[-1]) > 1 and "says: Updated to Hyssop" in said, said)
        said = use(wait(1))
        check("but only once", "tabs:" not in said and "Updated" not in said, said)
        said = use("gf", one)
        check("what the reader was told about folders is not told again", EXPLAINS in before and EXPLAINS not in said, (before, said))

        # what is not ours, not whole or not for this Mac
        install(old)
        changed = bytearray(good)
        changed[len(good) // 3] ^= 1
        tampered = make(NEW)
        with (tampered / "Contents/MacOS/hyssop").open("ab") as file:
            file.write(b"more")
        DAMAGED = "The download is damaged"
        for name, image, told in [
            ("an image by another certificate", image_of(new, "Somebody"), DAMAGED), ("an image with a byte that was changed", bytes(changed), DAMAGED),
            ("an application by another certificate", image_of(make(NEW, "Somebody")), DAMAGED), ("an application that was changed", image_of(tampered), DAMAGED),
            ("an older version under a new number", image_of(make("0.1.2")), "isn’t newer"), ("one for a newer macOS", image_of(make(NEW, needs="99.0")), "needs a newer version of macOS"),
        ]:
            release(image)
            stays(f"refused: {name}", use(TAKE, one), "The update couldn’t be installed.", told)
        for name, status, body in [("a download without end", 200, endless()), ("one that is not there", 404, [b""])]:
            release()
            Answer.answers[IMAGE] = status, body
            stays(f"refused: {name}", use(TAKE, one), "The update couldn’t be installed.")

        # what the reader does meanwhile
        release()
        Answer.answers[IMAGE] = 200, slowly(good)
        stays("the download can be cancelled", use(LOOK + "\r" + wait(10) + "\x1b" + wait(80), one), "Downloading")
        for name, answer, there in [("cancelling the question whether to save", "\x1b", OLD), ("not saving", chr(0xE000 + ord("d")), NEW), ("saving", "\r", NEW)]:
            release(good)
            install(old)
            before = two.stat().st_size
            said = use("gtwvesgT" + TAKE + answer + wait(10), one, two)
            check(f"after {name} it is {there}", "Do you want to save" in said and now() == there and ("starts:" in said) == (there == NEW) and (two.stat().st_size > before) == (answer == "\r"), (now(), said))
            use(wait(1))
        install(old)
        before = one.stat().st_size
        said = use("wves" + LOOK + (chr(0xE000 + ord("q")) + wait(5)) * 2 + "\x1b" + wait(10) + "\x1b" + wait(5), one)
        stays("quitting twice while it is offered saves nothing unseen: the question comes after that", said, "Do you want to save")
        check("and can be cancelled", one.stat().st_size == before, said)
        p = subprocess.Popen(**line("wves" + TAKE + wait(50) + chr(0xE000 + ord("d")), one))
        said = ""
        while "Do you want to save" not in said and p.poll() is None:
            said += p.stderr.readline()
        place.chmod(0o555)
        said += p.communicate(timeout=60)[1]
        place.chmod(0o755)
        check("if the two cannot change their places, the old one starts again", now() == OLD and "starts:" in said, (now(), said))
        said = use(wait(1))
        check("and says so", "says: The update couldn’t be installed." in said, said)

        # where it cannot be
        other = subprocess.Popen(**line(wait(255), two))
        time.sleep(3)
        stays("not while another window is open", use(TAKE, one), "Close the other Hyssop windows")
        other.kill()
        other.wait()
        place.chmod(0o555)
        release(good)
        said = use(LOOK + "\r", one)
        place.chmod(0o755)
        stays("nor in a folder that cannot be changed: the page is offered instead", said, "can’t update itself where it is", "Open Download Page")
        check("and nothing is fetched", "opens: " in said and len(Answer.asked) == 1, said)
        check("no image is left open", "/NSIRD_" not in subprocess.run(["mount"], capture_output=True, text=True).stdout)
    finally:
        place.chmod(0o755)
        subprocess.run(["defaults", "delete", IDENTIFIER], capture_output=True)
        (Path.home() / f"Library/Preferences/{IDENTIFIER}.plist").unlink(missing_ok=True)
print("all is right" if wrong == 0 else f"{wrong} checks went WRONG")
sys.exit(wrong > 0)
