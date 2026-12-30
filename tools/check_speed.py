#!/usr/bin/env python3
"""Checks that the program is still small, quick and calm: python3 -I tools/check_speed.py ONE.pdf TWO.pdf, with HYSSOP=PROGRAM for
another one than build/hyssop. The files are those that `check.sh` makes; they are only read. No window is shown.
It counts bytes, instructions, turns of the loop, pictures, and the memory at rest, which hardly change with how busy the Mac is, and no
time on the clock. Each limit is some way above what it was on 29 December 2026, which stands beside it. Who has a good reason to need more raises it."""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) != 3:
    sys.exit(__doc__)
one, two = sys.argv[1:]
hyssop = os.environ.get("HYSSOP", str(Path(__file__).resolve().parent.parent / "build/hyssop"))
domain = f"org.hyssop.check.speed{os.getpid()}"
work = tempfile.TemporaryDirectory()
# from the first page in every run
subprocess.run(["defaults", "write", domain, "opensWhereStopped", "0"], check=True)
# and without the tabs of the run before
subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)
env = {**os.environ, "HYSSOP_DEFAULTS": domain, "XDG_CONFIG_HOME": work.name, "HYSSOP_CHECK_SIZE": "{1000,800}"}
MOST_MEMORY = 85  # MB, of the window and its engines at rest
wrong = 0


def check(name, value, most, before, unit):
    global wrong
    wrong += value > most
    print(f"{'right' if value <= most else 'WRONG'}: {name}: {value} {unit}, at most {most} (was {before})", flush=True)


def pace(files, keys):
    run = subprocess.run([hyssop, "--pace", files, f"{work.name}/last.png", keys, str(MOST_MEMORY)], env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)
    said = re.search(r"key: (\d+) thousand.*?key: (\d+) thousand.*?at rest: (\d+) turns, (\d+) pictures, \d+ wakeups, \d+ us, (\d+) thousand.*?memory at rest: (\d+) and (\d+)", run.stderr, re.S)
    if run.returncode != 0 or not said:
        raise RuntimeError(f"hyssop ended with {run.returncode}: {run.stderr[-300:]}")
    return map(int, said.groups())


try:
    print(f"       size of the program: {os.path.getsize(hyssop) // 1000} KB (was 6060)")
    for name, files, keys in [("a document", two, ""), ("a search that is open", two, "/words"), ("a list", two, "gO"), ("two tabs, after a change", f"{two}:{one}", "gt")]:
        scrolled, redrawn, turns, pictures, instructions, window, engines = pace(files, keys)
        if not keys:
            check("a picture while the pages scroll by", scrolled, 4500, 2900, "thousand instructions")
            check("a picture of pages that are there", redrawn, 1800, 1410, "thousand instructions")
        # it goes up and down by 10 MB with what the graphics driver keeps
        check(f"memory at rest, {name}", (window + engines) // 10, MOST_MEMORY, 70, "MB")
        # five turns a second were 20, and each cost some 400 thousand instructions
        check(f"at rest for four seconds, {name}", turns, 6, 1, "turns of the loop")
        check("  and drawn meanwhile", pictures, 1, 0, "pictures")
        check("  and for all of it", instructions, 20000, 1800, "thousand instructions")
finally:
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    # an empty file stays
    (Path.home() / f"Library/Preferences/{domain}.plist").unlink(missing_ok=True)
print("all right" if not wrong else f"{wrong} wrong")
sys.exit(wrong > 0)
