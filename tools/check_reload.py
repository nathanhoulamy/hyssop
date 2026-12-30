#!/usr/bin/env python3
"""Changes PDFs while they are open in the real window, which is not shown, in the ways of LaTeX and others: python3 -I
tools/check_reload.py, with HYSSOP=PROGRAM for another one than build/hyssop. It makes its documents itself. The last line says how it
ended."""
import hashlib
import os
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

if len(sys.argv) != 1:
    sys.exit(__doc__)
hyssop = os.environ.get("HYSSOP", str(Path(__file__).resolve().parent.parent / "build/hyssop"))
domain = f"org.hyssop.check.reload{os.getpid()}"
work = tempfile.TemporaryDirectory()
folder = Path(work.name).resolve() / "a folder"
folder.mkdir()
paper = folder / "paper.pdf"
private = Path(subprocess.run(["getconf", "DARWIN_USER_CACHE_DIR"], capture_output=True, text=True).stdout.strip())
CTRL_TAB, ENTER = chr(0xE009), "\r"
# the program only waits, while the next step of a check is done: time for that, and for the new version to be there
WAIT = chr(0xE200 + 16)
# highlights the first words, which is saved nowhere
HIGHLIGHT = "wvees"
MARK = b"% made by check_reload"
wrong = 0


def check(name, good, told=""):
    global wrong
    wrong += not good
    print(f"{'right' if good else 'WRONG'}: {name}{'' if good else ': ' + str(told)}", flush=True)


def document(word, pages=6, size=(612, 792), locked=False):
    """Pages of lines with this word, two digits, all over them. If it is `locked`, the password is `a`, in the oldest way to lock a PDF."""
    pad = bytes.fromhex("28bf4e5e4e758a4164004e56fffa01082e2e00b6d0683e802f0ca9fe6453697a")
    name, padded = b"0123456789abcdef", (b"a" + pad)[:32]
    owner = rc4(hashlib.md5(padded).digest()[:5], padded)
    key = hashlib.md5(padded + owner + b"\xfc\xff\xff\xff" + name).digest()[:5]
    objects = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Count %d/Kids[%s]>>" % (pages, b" ".join(b"%d 0 R" % (4 + 2 * n) for n in range(pages))),
               b"<</Type/Font/Subtype/Type1/BaseFont/Times-Roman>>"]
    for n in range(pages):
        lines = "".join(f"({word} page{n + 1} line{i} {word} some {word} words {word} to {word} read {word} again) ' " for i in range(50))
        text = f"BT /F 11 Tf 13 TL 60 {size[1] - 32} Td {lines} ET".encode()
        if locked:
            text = rc4(hashlib.md5(key + (5 + 2 * n).to_bytes(3, "little") + b"\0\0").digest()[:10], text)
        objects += [b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 %d %d]/Resources<</Font<</F 3 0 R>>>>/Contents %d 0 R>>" % (*size, 5 + 2 * n),
                    b"<</Length %d>>stream\n%s\nendstream" % (len(text), text)]
    data, places = b"%PDF-1.4\n" + MARK + b"\n", []
    for i, o in enumerate(objects):
        places.append(len(data))
        data += b"%d 0 obj%s endobj\n" % (i + 1, o)
    table = b"".join(b"%010d 00000 n \n" % p for p in places)
    lock = b"/ID[<%s><%s>]/Encrypt<</Filter/Standard/V 1/R 2/P -4/O<%s>/U<%s>>>" % (name.hex().encode(), name.hex().encode(), owner.hex().encode(), rc4(key, pad).hex().encode())
    return data + b"xref\n0 %d\n0000000000 65535 f \n%strailer<</Size %d/Root 1 0 R%s>>\nstartxref\n%d\n%%%%EOF\n" % (len(places) + 1, table, len(places) + 1, lock if locked else b"", len(data))


def rc4(key, data):
    s, j, out = list(range(256)), 0, bytearray()
    for i in range(256):
        j = (j + s[i] + key[i % len(key)]) % 256
        s[i], s[j] = s[j], s[i]
    i = j = 0
    for b in data:
        i = (i + 1) % 256
        j = (j + s[i]) % 256
        s[i], s[j] = s[j], s[i]
        out.append(b ^ s[(s[i] + s[j]) % 256])
    return bytes(out)


def replace(data, file=paper):
    """As most do it: a new file takes the place."""
    new = file.with_suffix(".new")
    new.write_bytes(data)
    new.replace(file)


def write_slowly(data, file=paper, pause=0.05):
    """As LaTeX does it: the file is emptied, and grows for a while."""
    with open(file, "wb", buffering=0) as f:
        for i in range(8):
            f.write(data[len(data) * i // 8:len(data) * (i + 1) // 8])
            time.sleep(pause)


def run(keys, *steps, files=(paper,), **more):
    """Types the keys, and does one step at each WAIT. Gives what was told after each key, one line for each."""
    # where the last run has stopped
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    env = {**os.environ, "HYSSOP_DEFAULTS": domain, "XDG_CONFIG_HOME": work.name, "HYSSOP_CHECK_SIZE": "{600,500}", **more}
    program = subprocess.Popen([hyssop, "--keys", ":".join(map(str, files)), f"{work.name}/last.png", keys], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, cwd=folder)
    stop = threading.Timer(120, program.kill)
    stop.start()
    told, steps = [], list(steps)
    for line in program.stderr:
        if line.startswith("waiting"):
            if steps:
                steps.pop(0)()
        else:
            # without how long it took, as that has numbers like those of the versions
            told.append(line.strip().split(" (after")[0])
    stop.cancel()
    if program.wait() != 0:
        raise RuntimeError(f"hyssop ended with {program.returncode}: {told[-3:]}")
    return told


def after_waits(told):
    return [line for line in told if line.startswith(f"{ord(WAIT)} -> ")]


def state(line):
    return line.split(" -> ")[1]


def renewed(line):
    """What it is to be with version 22 in the place of version 11, of which the line may show only a half."""
    line = state(line).replace("11", "22")
    return line[:-1] + "2" if line.endswith("1") else line


def place(line):
    return state(line).split(";")[0]


def highlights(file):
    return subprocess.run([hyssop, "--annotations", str(file), "0"], capture_output=True, text=True).stdout.count('"Highlight"')


def left():
    """Copies that a program of this check has set aside."""
    out = []
    for file in private.glob("hyssop-open-*.pdf"):
        try:
            if MARK in file.read_bytes()[:64]:
                out.append(file.name)
        except OSError:
            pass
    return out


def frames(file):
    """The pictures in the film of a run, each once in a row."""
    out, data, at = [], Path(file).read_bytes(), 0
    while at + 16 <= len(data):
        _, width, height = struct.unpack_from("<dII", data, at)
        picture = hashlib.md5(data[at + 16:at + 16 + 4 * width * height]).hexdigest()
        at += 16 + 4 * width * height
        if not out or out[-1] != picture:
            out.append(picture)
    return out


def check_versions():
    old, new = document("11"), document("22")
    paper.write_bytes(old)
    before = run("3Gwwjj\x04w")[-1]
    for name, change in (("a file that takes its place", lambda: replace(new)), ("one that is written slowly", lambda: write_slowly(new)),
                         ("one that is deleted and made again", lambda: (paper.unlink(), time.sleep(0.4), paper.write_bytes(new)))):
        paper.write_bytes(old)
        told = run(f"3Gwwjj\x04w{WAIT}", change)
        now = after_waits(told)[-1]
        check(f"{name} is loaded, at the same place", "11" in before and state(now) == renewed(before), (before, now))

    paper.write_bytes(old)
    told = run(f"2Gma4G/line7{ENTER}{WAIT}n'a", lambda: replace(new))
    now = after_waits(told)[0]
    check("a search is one of the new version, and marks stay", "line7: 4 of 6" in now and "line7 22" in now and "page 2," in told[-1], told[-4:])

    paper.write_bytes(old)
    # what comes while half of it is there is still the old version
    told = run(f"w{WAIT}5Gw{WAIT}w", lambda: paper.write_bytes(new[:len(new) // 2]), lambda: paper.write_bytes(new))
    check("while half of the file is there, all of the old version is", "page5 line0 11" in told[-3] and "22" not in "".join(told[2:-2]), told)
    check("and the new one comes when it is whole", "line0 22" in told[-1], told[-1])

    for name, bad in (("garbage", b"no PDF at all" * 100), ("an empty file", b""), ("a PDF that is cut off", new[:-300])):
        paper.write_bytes(old)
        told = run(f"3Gw{WAIT}w{WAIT}w", lambda: paper.write_bytes(bad), lambda: paper.write_bytes(new))
        check(f"{name} is not shown, and the next version is", "page3 line0 11" in after_waits(told)[0] and "says" not in "".join(told[1:]) and "page3 line0 22" in after_waits(told)[1] and "page3 line0 11" in told[-3], told)
    paper.write_bytes(old)
    told = run(f"3Gw{WAIT}5Gw", paper.unlink)
    check("a file that is deleted can still be read", "page5 line0 11" in told[-1] and "says" not in "".join(told[1:]), told)


def check_other_pages():
    paper.write_bytes(document("11"))
    told = run(f"3Gma6Gw{WAIT}'a", lambda: replace(document("22", pages=2)))
    check("with fewer pages it goes on at the last one", place(after_waits(told)[0]).startswith("page 2,") and "says: " in told[-1], told)
    paper.write_bytes(document("11"))
    told = run(f"3Gw{WAIT}", lambda: replace(document("22", size=(842, 595))))
    check("pages may have another size", place(told[-1]).startswith("page 2, ") and "page3 line0 22" in told[-1], told)
    paper.write_bytes(document("11"))
    told = run(f"+++3Gwjjj\x04{WAIT}", lambda: replace(document("22")))
    check("a page that is zoomed in stays where it is", state(told[-1]) == renewed(told[-2]) != state(told[-2]), told[-2:])
    paper.write_bytes(b"garbage")
    told = run(f"{WAIT}w", lambda: replace(document("22")))
    check("a file that could not be opened opens once it can be", "page1 line0 22" in told[-1], told)


def check_changes():
    old, new = document("11"), document("22")
    paper.write_bytes(old)
    told = run(f"{HIGHLIGHT}{WAIT}:w{ENTER}:w kept{ENTER}:e!{ENTER}w", lambda: replace(new))
    said = after_waits(told)[0]
    check("with a highlight that is not saved the new version is only told of", ":e!" in said and "11" in said, said)
    check("and a save is refused", any("Not saved" in line for line in told) and paper.read_bytes() == new, told)
    check("a copy has the old version with the highlight", highlights(folder / "kept.pdf") == 1 and (folder / "kept.pdf").read_bytes().startswith(old), told)
    check(":e! loads the new one", "Reloaded" in told[-2] and "22" in told[-1] and highlights(paper) == 0, told[-2:])
    paper.write_bytes(old)
    told = run(f"{HIGHLIGHT}{WAIT}u{WAIT}w", lambda: replace(new))
    check("without the highlight it comes by itself", "11" in after_waits(told)[0] and "22" in after_waits(told)[1], told)
    paper.write_bytes(old)
    told = run(f"{HIGHLIGHT}:e!{ENTER}:w{ENTER}")
    check(":e! drops a highlight also if nobody has changed the file", "No changes to save" in told[-1] and paper.read_bytes() == old, told)
    paper.write_bytes(old)
    told = run(f"{HIGHLIGHT}{WAIT}:e!{ENTER}:w kept{ENTER}", lambda: replace(b"garbage"))
    check("and keeps it if the file cannot be read", "Not reloaded" in "".join(told), told)

    paper.write_bytes(old)
    keys = "".join(f"{k}Gwvees:w{ENTER}{WAIT}" for k in range(1, 6))
    told = run(keys)
    check("own saves are no change", all("says: Saved" in line and "11" in line for line in after_waits(told)) and paper.read_bytes().startswith(old), told)
    # and the first change by others after one is seen
    told = run(f"{HIGHLIGHT}:w{ENTER}{WAIT}w", lambda: replace(new))
    check("but one by others after a save is loaded", "22" in told[-1], told[-2:])


def engines():
    """Only those of the window that this check has started."""
    window = subprocess.run(["pgrep", "-f", work.name], capture_output=True, text=True).stdout.split()
    return subprocess.run(["pgrep", "-P", ",".join(window), "-f", "--", "--engine"], capture_output=True, text=True).stdout.split()


def check_odd_moments():
    paper.write_bytes(document("11"))
    killed = []

    def kill_engine():
        killed.extend(engines())
        for engine in killed:
            os.kill(int(engine), signal.SIGKILL)
    # what it was asked first gets no answer
    told = run(f"w{WAIT}5G{WAIT}3Gw", kill_engine)
    check("an engine that dies is started again", len(killed) == 1 and "page3 line0" in told[-1], (killed, told))

    paper.write_bytes(document("11", locked=True))
    told = run(f"a{ENTER}3Gw{WAIT}w", lambda: replace(document("22", locked=True)))
    check("the password is not asked for twice", "page3 line0 22" in told[-1], told[-2:])

    other = folder / "other.pdf"
    paper.write_bytes(document("11"))
    other.write_bytes(document("33"))
    told = run(f"w{CTRL_TAB}w{WAIT}{CTRL_TAB}w", lambda: replace(document("22")), files=(paper, other))
    check("a tab behind has the new version when it is seen", "33" in after_waits(told)[0] and "22" in told[-1], told)

    paper.write_bytes(document("11"))
    most = 0

    def keep_writing():
        nonlocal most
        end = time.monotonic() + 3
        while time.monotonic() < end:
            for k in range(100):
                paper.write_bytes(document(f"{k:02}", pages=2))
                time.sleep(0.005)
            most = max(most, len(engines()))
        replace(document("44"))
    # the last version comes after three seconds and more
    told = run(f"w{WAIT}w{chr(0xE200 + 60)}w", keep_writing)
    check("a file that changes all the time does not pile up engines, and ends with the last version", 0 < most <= 2 and "44" in told[-1], (most, told))


def check_flash():
    """All frames show the old version or the new one, and nothing in between."""
    for name, keys in (("", "3G"), (", also between two pages", "3G\x04jjjj")):
        old, new = document("11"), document("22")
        paper.write_bytes(old)
        film = f"{work.name}/film"
        run(f"{keys}{WAIT}{WAIT}", lambda: None, lambda: replace(new), HYSSOP_CHECK_FILM=film)
        seen = frames(film)
        run(keys + WAIT, HYSSOP_CHECK_FILM=film)
        final = frames(film)[-1]
        Path(film).unlink()
        check(f"nothing flashes{name}", seen[-1] == final and seen.count(final) == 1 and len(seen) > 2, seen)
        paper.write_bytes(old)
        run(keys + WAIT, HYSSOP_CHECK_FILM=film)
        first = frames(film)[-1]
        Path(film).unlink()
        check(f"and the old version stays until the new one is there{name}", seen[-2] == first, (first, seen))


try:
    check_versions()
    check_other_pages()
    check_changes()
    check_odd_moments()
    check_flash()
    check("nothing is left over", not left(), left())
finally:
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    (Path.home() / f"Library/Preferences/{domain}.plist").unlink(missing_ok=True)
print("all is right" if wrong == 0 else f"{wrong} checks went WRONG")
sys.exit(wrong > 0)
