#!/usr/bin/env python3
"""Scrolls in the real window as fingers on a trackpad and the wheels of mice do, and compares where the page is in every frame
with what was sent: tools/check_scrolling.py ONE.pdf TWO.pdf, with HYSSOP=PROGRAM for another one than build/hyssop. Then with the
tabs at other sides of the window: there the wheel has to move what is under it too, and the mouse to select what it did before.

Then the lists to choose from, with keys, the pointer and the wheel.

ONE needs ten pages that are higher than the window, and text on the first. No window is shown. The gestures are explained in app/swipes.blood. How many
frames there are says little while the Mac has much else to do, and is only told. The last line says how it ended: without one, the
check itself was stopped."""
import math
import os
import shutil
import subprocess
import sys
import tempfile
from collections import namedtuple
from pathlib import Path

Frame = namedtuple("Frame", "ms tab gone aside zoom sheet strip row list missing")
PIXELS = 2  # in a point
REFRESH = 1000 / 60
ROW = 30  # points of a row in a list
CTRL_TAB, CMD_SLASH, G, O, J, PLUS = 0xE009, 31, 103, 79, 106, 43

sys.stdout.reconfigure(line_buffering=True)
if len(sys.argv) != 3:
    sys.exit(__doc__)
one, two = sys.argv[1:]
hyssop = os.environ.get("HYSSOP", str(Path(__file__).resolve().parent.parent / "build/hyssop"))
domain = f"org.hyssop.Hyssop.check{os.getpid()}"
work = tempfile.TemporaryDirectory()
env = {**os.environ, "HYSSOP_DEFAULTS": domain, "XDG_CONFIG_HOME": work.name, "HYSSOP_CHECK_SIZE": "{1000,800}", "HYSSOP_CHECK_FILES": f"{one}:{two}"}
wrong = 0


def scroll(gestures, files=one, at="500 400"):
    """The frames, the last of them before each `s`, the points that faded, with a minus if they went up, and when each gesture began."""
    script = f"h {at}, {gestures}, s 0 0"
    try:
        run = subprocess.run([hyssop, "--scroll", files, f"{work.name}/last.png", script], env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)
    except subprocess.TimeoutExpired:
        raise RuntimeError(f"no end after two minutes: {script}") from None
    frames, stops, faded, began = [], [], 0.0, []
    for line in run.stderr.splitlines():
        kind, *words = line.split() or [""]
        if kind == "F":
            frames.append(Frame(*map(float, words)))
        elif kind == "M":
            faded += float(words[1])
        elif kind == "G":
            began.append((words[1], float(words[0])))
            if words[1] == "s":
                stops.append(frames[-1] if frames else None)
    if run.returncode != 0 or not frames:
        raise RuntimeError(f"hyssop ended with {run.returncode} after {len(frames)} frames of {script}: {run.stderr[-300:]}")
    return frames, stops, faded, began


def check(name, good, told=""):
    global wrong
    wrong += not good
    print(f"{'right' if good else 'WRONG'}: {name}{': ' + told if told else ''}")


def near(a, b, by=2.0):
    return abs(a - b) <= by


def went(name, frames, points, by=2.0):
    check(name, near(frames[-1].gone, points * PIXELS, by), f"{frames[-1].gone:.1f} of {points * PIXELS:.1f} pixels")


def check_places():
    for name, files, first in [("one document", one, ""), ("two tabs", f"{one}:{two}", ""), ("from the start page", "", "o 0 0, p 1000 0, ")]:
        went(f"fingers up, {name}", scroll(first + "t 0 -300", files)[0], 300)
        went(f"fingers up and down, {name}", scroll(first + "t 0 -300, t 0 120", files)[0], 180)
    frames = scroll("t 0 -300", f"{one}:{two}", "500 10")[0]
    check("over the strip of tabs the page stays", frames[-1].gone == 0)


def set_side(side):
    subprocess.run(["defaults", "write", domain, "tabs", side], check=True)


def selected(points):
    """What a pull from one point of the window to another selects."""
    (a, b), (c, d) = points
    run = subprocess.run([hyssop, "--mouse", f"{one}:{two}", f"{work.name}/last.png", "y", f"d {a} {b}, m {(a + c) / 2} {(b + d) / 2}, m {c} {d}, u {c} {d}"], env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)
    return run.stderr.partition("copied: ")[2].partition(" -> ")[0]


# where the pages are in a window of 1000 by 800: their left, their top and their width, and a point of the tabs
SIDES = {"top": (0, 40, 1000, "500 20"), "bottom": (0, 0, 1000, "500 780"), "left": (220, 0, 780, "100 300"), "right": (0, 0, 780, "900 300")}


def check_sides():
    texts = {}
    # so many do not fit along any side
    copies = [shutil.copy(two, f"{work.name}/{i}.pdf") for i in range(40)]
    for side, (left, top, width, tabs) in SIDES.items():
        set_side(side)
        # the pages are as wide as their room, so their points are these parts of it
        texts[side] = selected([(left + x * width, top + y * width) for x, y in [(0.25, 0.33), (0.7, 0.6)]])
        if side in ("left", "bottom"):
            went(f"fingers up, tabs at the {side}", scroll("t 0 -300", f"{one}:{two}")[0], 300)
            frames = scroll("t 0 -300", ":".join(copies), tabs)[0]
            check(f"over the tabs at the {side} they move, and the page stays", frames[-1].gone == 0 and near(frames[-1].strip, 300), f"{frames[-1].strip:.0f} of 300 points")
    set_side("top")
    check("the mouse selects the same with the tabs at each side", len(texts["top"]) > 20 and len(set(texts.values())) == 1, f"{ {side: len(text) for side, text in texts.items()} } letters")


def check_devices():
    frames, _, faded, _ = scroll("f 0 -400")
    went("a flick, with all that fades", frames, 400 - faded, 3)
    gaps = [b.ms - a.ms for a, b in zip(frames, frames[1:])]
    refreshes = (frames[-1].ms - frames[0].ms) / REFRESH
    print(f"       {len(frames)} frames in {refreshes:.0f} refreshes, {sum(g < REFRESH * 0.6 for g in gaps)} too soon and {sum(g > REFRESH * 1.5 for g in gaps)} late")
    check("no frame without a page", not any(f.missing for f in frames))
    check("and never back", all(b.gone >= a.gone for a, b in zip(frames, frames[1:])))
    # the toolkit keeps no more than some hundred events for a window that stands still, so a few of the last may be missing
    frames, _, faded, _ = scroll("f 0 -400, b 1500 0")
    went("a flick on a Mac that is busy", frames, 400 - faded, 100)
    went("less than a point with each event", scroll("t 0 -7.5")[0], 7.5, 0.1)
    went("five notches add up", scroll("n 0 -5")[0], 5 * 40)
    went("and back", scroll("n 0 -5, n 0 3")[0], 2 * 40)
    went("a wheel with high resolution", scroll("r 0 -200")[0], 200)


def flicked(ms):
    """Pixels that `f 0 -400` has sent after so long, as Swipes.make and Swipes.fade do."""
    events = int(ms / 8)
    return 400 / 30 * PIXELS * (min(events, 30) + sum(math.exp(-i * 8 / 325) for i in range(1, events - 30)))


def cut_short(what, files=one):
    """The frames of a flick that `what` ends, and the pixels that were sent by the first frame after it: on a busy Mac the program
    comes to `what` some events later, and those before it count. Again if all was over before, on a busy Mac."""
    for _ in range(5):
        frames, _, _, began = scroll(f"f 0 -400, p 100 0, {what}", files)
        begins = [ms for letter, ms in began if letter == "f"][0]
        ends = [ms for letter, ms in began if letter in "kl"][0]
        ends = next((f.ms for f in frames if f.ms > ends), ends)
        # an event may come a little after its time, never before
        due = flicked(ends - begins) + 30
        if due < 1700:
            return frames, due
    raise RuntimeError(f"this Mac is too busy to end a flick in the middle: {what}")


def check_ends_of_fading():
    for name, files, keys in [("another tab", f"{one}:{two}", [CTRL_TAB]), ("the sheet of keys", one, [CMD_SLASH]), ("a list", one, [G, O])]:
        frames, due = cut_short(", ".join(f"k {k} 0" for k in keys), files)
        last = frames[-1]
        before = [f for f in frames if f.tab == 0]
        # a list opens with its second key
        due += 60 * (len(keys) - 1)
        check(f"{name} is not moved by what fades", (last.tab == 0 or last.gone == 0) and last.sheet == 0 and last.row == 0 and before[-1].gone < due, f"the page stays at {before[-1].gone:.0f}, {due:.0f} at most")
    frames, due = cut_short("l 0 0, p 500 0, u 0 0")
    check("fingers that touch end it", frames[-1].gone < due, f"{frames[-1].gone:.0f} pixels, {due:.0f} at most")
    frames, due = cut_short(f"k {J} 0")
    check("a key ends it, and does what it does", frames[-1].gone < due + 100, f"{frames[-1].gone:.0f} pixels, {due + 100:.0f} at most")


def check_lists():
    """In the list of the start page: the row that is drawn as the chosen one, by keys, by the pointer and by the wheel."""
    env["HYSSOP_CHECK_LIST"] = ":".join(f"/a/{i}.pdf" for i in range(60))
    ctrl = {name: f"k {ord(name) - 96} 0" for name in "npjk"}
    for name, script, row in [("Ctrl-n", [ctrl["n"]] * 3, 3), ("Ctrl-j", [ctrl["j"]] * 3, 3), ("Ctrl-p", [ctrl["n"]] * 3 + [ctrl["p"]], 2), ("Ctrl-k", [ctrl["n"]] * 3 + [ctrl["k"]], 2),
                              ("Ctrl-n held down", [ctrl["n"]] * 30, 30), ("the arrow", ["k 63233 0"] * 2, 2)]:
        frames = scroll(", ".join(f"{key}, p 20 0" for key in script), "")[0]
        check(f"{name} moves the choice in a list", frames[-1].row == row, f"row {frames[-1].row:.0f} of {row}")
    _, stops, _, _ = scroll(f"{ctrl['n']}, s 0 0, h 500 401, s 0 0, t 0 -300, s 0 0, h 500 402", "")
    resting, under, turned, moved = [f.row for f in stops]
    up = [f.list * ROW for f in scroll(f"{ctrl['n']}, t 0 -47", "")[0]]
    check("fingers move a list by pixels", near(up[-1], 47, 0.51) and max(b - a for a, b in zip(up, up[1:])) < ROW / 2, f"{up[-1]:.1f} of 47 points")
    frames, stops, faded, _ = scroll(f"{ctrl['n']}, f 0 -200, s 0 0, n 0 -1", "")
    check("and it goes on as the system says, without a step back", near(stops[0].list * ROW, 200 - faded, 3) and all(b.list >= a.list for a, b in zip(frames, frames[1:])), f"{stops[0].list * ROW:.0f} of {200 - faded:.0f} points")
    key = scroll(f"{ctrl['n']}, t 0 -47, s 0 0, {ctrl['p']}", "")[0][-1]
    check("a notch ends at a whole row, and a key brings the row that it chooses in whole", frames[-1].list % 1 == 0 and (key.row, key.list) == (1, 1), f"{frames[-1].list:.2f}, {key.list:.2f}")
    check("a pointer that moves chooses the row under it, and one that rests does not", resting == 1 < under and turned > under and moved == turned + under, f"rows {resting:.0f}, {under:.0f}, {turned:.0f}, {moved:.0f}")


def check_directions():
    wide = f"k {PLUS} 0, k {PLUS} 0, k {PLUS} 0, s 0 0, "
    down, across, both = [scroll(wide + g)[0][-1] for g in ("t -30 -100", "t -80 -20", "t -80 -80")]
    check("a page wider than the window goes down only", near(down.gone, 200) and down.aside == 0)
    check("or across only", across.gone == 0 and near(across.aside, 160))
    check("or both ways", near(both.gone, 160) and near(both.aside, 160))
    narrow = scroll("t -30 -100")[0][-1]
    check("a page that is not wider goes down", near(narrow.gone, 200) and narrow.aside == 0)


def check_soft_ends():
    for name, rest in [("", "p 100 0, u 0 0"), (", also if nobody tells that they lift", "p 2500 0"), (", also on a Mac that is busy", "b 1500 0, u 0 0"), (", also if both", "b 2500 0")]:
        frames = scroll(f"g 0 200, {rest}")[0]
        lowest = min(f.gone for f in frames)
        check(f"fingers pull the first page down a little, and it comes back{name}", -200 < lowest < -50 and frames[-1].gone == 0, f"{lowest:.0f}, then {frames[-1].gone:.0f} pixels")
    frames = scroll("t 0 -500, f 0 400")[0]
    lowest = min(f.gone for f in frames)
    check("what fades bounces at the end", -150 < lowest < -5 and frames[-1].gone == 0, f"{lowest:.0f} pixels")


def check_zoom():
    frames, stops, _, _ = scroll("t 0 -200, s 0 0, z 0 3, s 0 0, z 0 -3", at="300 300")
    before, larger, after = stops[0], stops[1], frames[-1]
    check("Cmd and up is larger, and down as it was", larger.zoom > 1.2 and near(after.zoom, 1, 0.001) and near(after.gone, before.gone), f"{larger.zoom:.2f}")


try:
    subprocess.run(["defaults", "write", domain, "opensWhereStopped", "0"], check=True)
    # nor with the tabs of the run before
    subprocess.run(["defaults", "write", domain, "reopensTabs", "0"], check=True)
    for part in (check_places, check_sides, check_devices, check_ends_of_fading, check_lists, check_directions, check_soft_ends, check_zoom):
        part()
except RuntimeError as e:
    check("the check goes through to its end", False, str(e))
finally:
    # an empty file stays after the first
    subprocess.run(["defaults", "delete", domain], capture_output=True)
    (Path.home() / f"Library/Preferences/{domain}.plist").unlink(missing_ok=True)
print(f"{wrong} wrong" if wrong else "all right")
sys.exit(wrong > 0)
