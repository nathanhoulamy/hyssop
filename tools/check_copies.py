#!/usr/bin/env python3
"""Saves copies, also in place of a save into a signed document, gives a password, and prints, in the real window, which is not shown:
python3 -I tools/check_copies.py FILE.pdf, with HYSSOP=PROGRAM for another one than build/hyssop. FILE needs text on its first page
and three pages or more; it is only read. Nothing reaches a printer: what the panel would do is in the environment, and is always
"Save as PDF". The last line says how it ended."""
import ctypes
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

if len(sys.argv) != 2:
    sys.exit(__doc__)
hyssop = os.environ.get("HYSSOP", str(Path(__file__).resolve().parent.parent / "build/hyssop"))
domain = f"org.hyssop.check.copy{os.getpid()}"
work = tempfile.TemporaryDirectory()
# with a link in it, as `/var` is one, no path would be the one that the window tells
folder = Path(work.name).resolve() / "a folder"
folder.mkdir()
paper = folder / "paper.pdf"
shutil.copyfile(sys.argv[1], paper)
before = paper.read_bytes()
private = Path(subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True).stdout.strip())
SHIFT_CMD_S, CMD_P, CTRL_TAB = chr(0xE000 + ord("S")), chr(0xE000 + ord("p")), chr(0xE009)
# highlights the first words, which is saved nowhere
HIGHLIGHT = "wvees"
wrong = 0


def check(name, good, told=""):
    global wrong
    wrong += not good
    print(f"{'right' if good else 'WRONG'}: {name}{'' if good else ': ' + str(told)}", flush=True)


# every run has only its own document
subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)


def type_keys(keys, file=paper, **more):
    env = {**os.environ, "HYSSOP_DEFAULTS": domain, "XDG_CONFIG_HOME": work.name, "HYSSOP_CHECK_SIZE": "{600,500}", **more}
    run = subprocess.run([hyssop, "--keys", str(file), f"{work.name}/last.png", keys], env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120, cwd=folder)
    if run.returncode != 0:
        raise RuntimeError(f"hyssop ended with {run.returncode}: {run.stderr[-300:]}")
    return run.stderr


def highlights(file):
    return subprocess.run([hyssop, "--annotations", str(file), "0"], capture_output=True, text=True).stdout.count('"Highlight"')


def left():
    return [p.name for p in private.glob("hyssop-*.pdf")] + [p.name for p in folder.glob(".saving-*")]


def make_signed(file):
    """One page of text with a signature that covers all of the file. It is no real one, which nobody here looks at."""
    text = b"BT /F 20 Tf 20 100 Td (Some words that were signed) Tj ET"
    objects = [b"<</Type/Catalog/Pages 2 0 R/AcroForm<</Fields[<</FT/Sig/T(a)/V 6 0 R>>]>>>>", b"<</Type/Pages/Count 1/Kids[3 0 R]>>",
               b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 200]/Resources<</Font<</F 5 0 R>>>>/Contents 4 0 R>>",
               b"<</Length %d>>stream\n%s\nendstream" % (len(text), text), b"<</Type/Font/Subtype/Type1/BaseFont/Times-Roman>>",
               b"<</Type/Sig/Filter/Adobe.PPKLite/ByteRange[0 AAAAAA BBBBBB CCCCCC]/Contents<00>>>"]
    data, places = b"%PDF-1.4\n", []
    for i, o in enumerate(objects):
        places.append(len(data))
        data += b"%d 0 obj%s endobj\n" % (i + 1, o)
    table = b"".join(b"%010d 00000 n \n" % p for p in places)
    data += b"xref\n0 7\n0000000000 65535 f \n%strailer<</Size 7/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % (table, len(data))
    start = data.index(b"<00>")
    for name, number in ((b"AAAAAA", start), (b"BBBBBB", start + 4), (b"CCCCCC", len(data) - start - 4)):
        data = data.replace(name, b"%06d" % number)
    file.write_bytes(data)
    return data


def check_signed():
    """The question before the first save: Return is for Save a Copy, and Escape for Cancel."""
    signed, copy = folder / "signed.pdf", folder / "unsigned.pdf"
    was = make_signed(signed)
    place = {"HYSSOP_CHECK_FILES": str(copy)}
    said = type_keys(HIGHLIGHT + ":w\r\x1b", signed)
    check("a save into a signed document asks, and Escape saves nothing", signed.read_bytes() == was and "Saved" not in said, said)
    said = type_keys(HIGHLIGHT + ":w\r\r", signed, **place)
    check("Return saves a copy instead", signed.read_bytes() == was and highlights(copy) == 1 and "Copy saved to" in said, said)
    # to close with changes asks whether to save first
    for name, keys in ((":wq", ":wq\r\r"), (":q", ":q\r\r\r")):
        copy.unlink(missing_ok=True)
        said = type_keys(HIGHLIGHT + keys, signed, **place)
        check(f"and so it does after {name}", signed.read_bytes() == was and copy.exists() and highlights(copy) == 1, said)
    said = type_keys(HIGHLIGHT + ":w!\r", signed)
    now = signed.read_bytes()
    check(":w! saves without asking, and only adds", now.startswith(was) and len(now) > len(was) and highlights(signed) == 1, said)
    said = type_keys("www" + HIGHLIGHT + ":w\r", signed)
    check("what was changed after signing is not asked about", highlights(signed) == 2 and "says: Saved" in said, said)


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


def make_locked(file, password, permissions):
    """Two pages of text that need this password, in the oldest way to lock a PDF, which takes nothing but Python."""
    pad = bytes.fromhex("28bf4e5e4e758a4164004e56fffa01082e2e00b6d0683e802f0ca9fe6453697a")
    name, word = b"0123456789abcdef", (password.encode("latin-1") + pad)[:32]
    owner = rc4(hashlib.md5(word).digest()[:5], word)
    key = hashlib.md5(word + owner + (permissions & 0xFFFFFFFF).to_bytes(4, "little") + name).digest()[:5]
    objects = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Count 2/Kids[3 0 R 4 0 R]>>"]
    objects += [b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 200]/Resources<</Font<</F 7 0 R>>>>/Contents %d 0 R>>" % n for n in (5, 6)]
    for n in (5, 6):
        text = b"BT /F 20 Tf 20 100 Td (Secret words, page %d) Tj ET" % (n - 4)
        objects.append(b"<</Length %d>>stream\n%s\nendstream" % (len(text), rc4(hashlib.md5(key + n.to_bytes(3, "little") + b"\0\0").digest()[:10], text)))
    objects.append(b"<</Type/Font/Subtype/Type1/BaseFont/Times-Roman>>")
    data, places = b"%PDF-1.4\n", []
    for i, o in enumerate(objects):
        places.append(len(data))
        data += b"%d 0 obj%s endobj\n" % (i + 1, o)
    table = b"".join(b"%010d 00000 n \n" % p for p in places)
    lock = b"/ID[<%s><%s>]/Encrypt<</Filter/Standard/V 1/R 2/P %d/O<%s>/U<%s>>>" % (name.hex().encode(), name.hex().encode(), permissions, owner.hex().encode(), rc4(key, pad).hex().encode())
    file.write_bytes(data + b"xref\n0 8\n0000000000 65535 f \n%strailer<</Size 8/Root 1 0 R%s>>\nstartxref\n%d\n%%%%EOF\n" % (table, lock, len(data)))


def check_locked():
    """The question for a password. That of the hidden run is in its arguments, which only a check does."""
    locked, forbids, printed = folder / "locked.pdf", folder / "forbids.pdf", folder / "unlocked.pdf"
    make_locked(locked, "dueño", -4)
    make_locked(forbids, "dueño", -8)
    was, place = locked.read_bytes(), {"HYSSOP_CHECK_PRINT": f"1-2:{printed}"}
    said = type_keys("ww\r\x1bw\rdueño\rww", locked)
    check("a wrong password asks again, Escape puts it off, and the right one opens", "Press Enter to type the password" in said and said.count("cursor on page 1") == 2 and "words, page 1" in said, said)
    said = type_keys(f"du{CTRL_TAB}w{CTRL_TAB}dueño\rw{CTRL_TAB}w", f"{locked}:{paper}:{forbids}")
    check("each tab asks when it is seen, and the others can be used", said.count("cursor on page 1") >= 2 and "paper *forbids" in said and "tabs: *locked" in said and "tabs: locked *paper" in said, said)
    type_keys(CTRL_TAB, f"{locked}:{paper}")
    subprocess.run(["defaults", "write", domain, "reopensTabs", "1"], check=True)
    said = type_keys(f"w{CTRL_TAB}dueño\rww", "")
    subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)
    check("among the tabs of last time it asks only when it is seen", "tabs: locked *paper" in said.split("\n57353")[0] and "words, page 1" in said and "tabs: *locked paper" in said, said)
    said = type_keys("dueño\ra:w\r:w open.pdf\r", locked)
    check("nothing is written into it, and a copy is as it is", "is encrypted" in said and locked.read_bytes() == was and (folder / "open.pdf").read_bytes() == was, said)
    said = type_keys("dueño\r" + CMD_P, locked, **place)
    check("it is printed without a password", printed.exists() and b"/Encrypt" not in printed.read_bytes() and len(re.findall(rb"/Type\s*/Page\b(?!s)", printed.read_bytes())) == 2, said)
    printed.unlink(missing_ok=True)
    said = type_keys("dueño\r" + CMD_P, forbids, **place)
    check("unless it forbids that", not printed.exists() and "doesn't allow printing" in said, said)


def check_sandbox():
    """What reads a PDF can write nothing, use no network, start nothing and read nothing else of the reader's: macOS is asked about each
    of these processes while it runs."""
    denies = ctypes.CDLL(None).sandbox_check
    denies.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int]
    home = ctypes.c_char_p(str(Path.home()).encode())
    for name, words in (("the engine", ["--engine", paper]), ("the process that prints", ["--on-paper", paper, "1", "3", "595", "842"])):
        # nobody takes what it says, so it stays
        with subprocess.Popen([hyssop, *words], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as process:
            end, denied = time.time() + 10, []
            while time.time() < end and process.poll() is None and denied != [1] * 4:
                denied = [denies(process.pid, what, 0) for what in (b"file-write-data", b"network-outbound", b"process-fork")] + [denies(process.pid, b"file-read-data", 1, home)]
            process.kill()
        check(f"{name} is in its sandbox", denied == [1] * 4, denied)


old, usual = highlights(paper), left()
try:
    said = type_keys(HIGHLIGHT + ":w new\r")
    check(":w PATH writes a copy with what is not saved", highlights(folder / "new.pdf") == old + 1 and "Copy saved to" in said, said)
    check("and only adds to it", (folder / "new.pdf").read_bytes().startswith(before))
    said = type_keys(HIGHLIGHT + ":w new\r:w! new\r")
    check("another file is written over only by :w!", "already exists" in said and ":w! " in said and "Copy saved to" in said, said)
    check(":w PATH without changes copies the bytes", type_keys(":w same.pdf\r") and (folder / "same.pdf").read_bytes() == before)
    (folder / "link.pdf").symlink_to(paper)
    said = type_keys(":w! link.pdf\r") + type_keys(":w! paper\r")
    check("the document itself is refused, by a link too", said.count("this is the open document") >= 2, said)
    said = type_keys(HIGHLIGHT + SHIFT_CMD_S, HYSSOP_CHECK_FILES=str(folder / "chosen.pdf"))
    check("Save a Copy offers a name and takes the place that is chosen", "offered: paper copy" in said and highlights(folder / "chosen.pdf") == old + 1, said)
    said = type_keys(HIGHLIGHT + CMD_P, HYSSOP_CHECK_PRINT=f"2-3:{folder}/printed.pdf")
    printed = folder / "printed.pdf"
    check("a print has the pages that were chosen", printed.exists() and "page 2, line" in type_keys("w", printed) and "page 3, line" in type_keys("Gw", printed), said)
    check("the document is as it was", paper.read_bytes() == before)
    check_signed()
    check_locked()
    check_sandbox()
    check("nothing is left over", left() == usual, left())
finally:
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    (Path.home() / f"Library/Preferences/{domain}.plist").unlink(missing_ok=True)
print("all is right" if wrong == 0 else f"{wrong} checks went WRONG")
sys.exit(wrong > 0)
