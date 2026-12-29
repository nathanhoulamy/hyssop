"""Compares what the reader finds for the references of a PDF with the links that the file has.

    python tools/check_references.py [--show N] [--boxes FOLDER] build/hyssop FILE.pdf...

Needs PyMuPDF, which reads the links on its own, so the engine of the reader is checked too. A mention counts as right if its
target is where the link under it goes, or is called what the link says it is for. Links to notes are left out. "linked" are the links over text such as "Fig. 3" or "[12]", "bad link" those that go to something else than they say, "missed" those of them
under which no mention was found, "none" the mentions that lead nowhere, "wrong" those that lead elsewhere.
--show prints N of the missed, wrong and unresolved ones; --boxes draws the box of each target as a PNG, to look at them.
"""
import argparse
import collections
import os
import re
import subprocess

import pymupdf

KINDS = ["Citation", "Figure", "Table", "Algorithm", "Equation", "Section", "Statement"]
# points from the place of a link to the top of the target it is for: up, down. A link goes a line or so above its target
SLACK = {"Citation": (7, 16), "Section": (45, 45), "Statement": (45, 45)}
# what the names of destinations made by LaTeX begin with
NAMES = [("cite", "Citation"), ("figure", "Figure"), ("subfigure", "Figure"), ("table", "Table"), ("alg", "Algorithm"),
         ("equation", "Equation"), ("section", "Section"), ("subsection", "Section"), ("subsubsection", "Section"),
         ("appendix", "Section"), ("theorem", "Statement"), ("lemma", "Statement"), ("definition", "Statement")]


def floats(text):
    return [float(x) for x in text.split()]


def run(reader, path):
    out = subprocess.run([reader, "--references", path], capture_output=True, text=True, check=True)
    print("   ", out.stderr.strip())
    rows = collections.defaultdict(list)
    for line in out.stdout.split("\n"):
        if line:
            kind, *rest = line.split("\t")
            rows[kind].append([x.removeprefix("Kind.") for x in rest])
    return rows


def label_of(doc, link, name):
    """What the link says it is for, as some programs write it: "reference.12", "temp:intralink-c12"."""
    title = doc.xref_get_key(link["xref"], "T")[1] if link.get("xref") else ""
    found = re.fullmatch(r"reference\.(\d+)|equation\.([\d.]+)|temp:intralink-c(\d+)", name or title)
    return next((g for g in found.groups() if g), None) if found else None


def file_links(doc):
    """Links to places: page, box, destination, kind if its name says it, the name, what it is for."""
    for page in doc:
        for link in page.get_links():
            if link["kind"] not in (pymupdf.LINK_GOTO, pymupdf.LINK_NAMED) or link.get("page", -1) < 0 or not link.get("to"):
                continue
            to = link["to"]
            if link["kind"] == pymupdf.LINK_NAMED:
                to = pymupdf.Point(to.x, to.y)
            name = link.get("nameddest") or link.get("name") or ""
            kind = next((k for prefix, k in NAMES if name.lower().startswith(prefix)), None)
            yield page.number, pymupdf.Rect(link["from"]), (link["page"], to.x, to.y), kind, name, label_of(doc, link, name)


def says(link, kind, name, target):
    """Whether the name of the destination has the number of the target that was found, near there."""
    number = link[4].split(".", 1)[-1]
    known = link[5] == name.strip() or link[3] == kind and number == name.split()[-1]
    return known and abs(link[2][0] - target["page"]) <= 1


def is_bad(link, kind, name):
    """Links to a section that go to a figure, or from an appendix to the section with the same place in the order: the writer's
    label was in the wrong place, or LaTeX gave one name to two things."""
    return kind == "Section" and (link[3] in ("Figure", "Table") or name.strip().isalpha() and re.fullmatch(r"section\.\d+", link[4]))


def over(a, b):
    return (a & b).get_area() > 0.4 * min(a.get_area(), b.get_area())


def is_right(kind, link, target):
    page, _, y = link
    # the link is at the foot of a page and its target at the top of the next one
    if page + 1 == target["page"] and y > 600 and target["head"][1] < 110:
        return True
    if page != target["page"]:
        return False
    if kind in SLACK:
        up, down = SLACK[kind]
        return -up <= target["head"][1] - y <= down
    return target["box"][1] - 45 <= y <= target["box"][3] + 12


def check(reader, path, show):
    doc = pymupdf.open(path)
    rows = run(reader, path)
    links = list(file_links(doc))
    lists = {page for page, n in collections.Counter(p for p, _, _, k, _, _ in links if k == "Section").items() if n > 14}
    count = collections.defaultdict(collections.Counter)
    notes = collections.defaultdict(list)
    boxes = collections.defaultdict(list)
    first = {}
    for kind, name, page, shown, text, link, target in rows["M"]:
        page = int(page)
        parts = [pymupdf.Rect(floats(b)) for b in shown.split(";")]
        boxes[page] += parts
        under = [l for l in links if l[0] == page and over(l[1], parts[-1])]
        note = any(l[4].startswith("Hfootnote") for l in under)
        same_page = link != "-" and int(link.split()[0]) == page and kind == "Citation" and name.strip().isdigit()
        if note or same_page:
            count[kind]["notes"] += 1
            if target != "-":
                notes["note taken for a citation"].append(f"{name} p{page + 1} '{text}'")
            continue
        c = count[kind]
        c["mentions"] += 1
        # one link over "[1,2]" goes to the first of them
        if any(first.setdefault((page, *l[1]), name) != name for l in under):
            c["shares a link"] += 1
            continue
        found = None
        if target != "-":
            v = floats(target)
            found = {"page": int(v[0]), "head": v[1:5], "box": v[5:9]}
            c["found"] += 1
        if link == "-":
            c["found, no link"] += found is not None
            if found is None:
                notes["none, no link"].append(f"{kind} {name} p{page + 1} '{text}'")
            else:
                notes["found, no link"].append(f"{kind} {name} p{page + 1} '{text}' -> p{found['page'] + 1} y{found['head'][1]:.0f}")
            continue
        v = floats(link)
        c["linked"] += 1
        if found is None:
            c["none"] += 1
            notes["none"].append(f"{kind} {name} p{page + 1} '{text}' link -> p{int(v[0]) + 1} y{v[2]:.0f}")
        elif is_right(kind, (int(v[0]), v[1], v[2]), found) or any(says(l, kind, name, found) for l in under):
            c["right"] += 1
        else:
            if any(is_bad(l, kind, name) for l in under):
                c["bad link"] += 1
                notes["bad link"].append(f"{kind} {name} p{page + 1} -> p{found['page'] + 1} y{found['head'][1]:.0f}, but the link goes to {under[0][4]}")
                continue
            c["wrong"] += 1
            notes["wrong"].append(f"{kind} {name} p{page + 1} '{text}' -> p{found['page'] + 1} y{found['head'][1]:.0f}, link -> p{int(v[0]) + 1} y{v[2]:.0f} {' '.join(l[4] for l in under)}")
    for page, box, to, kind, name, _ in links:
        if page in lists:
            continue
        if any(over(box, b) for b in boxes[page]):
            continue
        text = doc[page].get_textbox(box + (-1, 1, 1, -1)).strip().replace("\n", " ")
        if kind is None and not re.search(r"\d", text):
            continue
        if name.startswith(("Hfootnote", "page", "temp:intralink-n", "temp:intralink-LCOLLAB")):
            continue
        count[kind or "other"]["missed"] += 1
        notes["missed"].append(f"{kind} p{page + 1} '{text}' ({name})")
    ours = sum(1 for r in rows["L"] if re.fullmatch(r"\d+ \S+ \S+", r[2]))
    print(f"    links to places: {ours} from the engine, {len(links)} from PyMuPDF")
    check_contents(doc, rows)
    for title, lines in notes.items():
        step = max(1, len(lines) // show) if show else 1
        for line in lines[::step][:show]:
            print(f"      {title}: {line}")
    return doc, rows, count


def plain(title):
    return re.sub(r"[^a-z0-9]", "", title.lower())


def check_contents(doc, rows):
    """How many of the chapters of the file are in the table of contents made of headings, and the other way round."""
    truth = [(plain(t), p - 1) for _, t, p in doc.get_toc()]
    made = [(plain(t), int(to.split()[0])) for _, t, to in rows["C"]]
    if not truth:
        print(f"    contents: {len(made)} headings, the file has none")
        return

    def same(a, b):
        return a[1] == b[1] and (a[0].endswith(b[0]) or b[0].endswith(a[0])) and a[0] and b[0]

    right = sum(any(same(m, t) for t in truth) for m in made)
    there = sum(any(same(m, t) for m in made) for t in truth)
    print(f"    contents: {right} of {len(made)} headings are in the file's, {there} of its {len(truth)} were found")


def draw(doc, rows, folder):
    """One picture for each page with targets: their boxes and names."""
    stem = os.path.splitext(os.path.basename(doc.name))[0]
    colours = {"Citation": (0, .5, 0), "Figure": (1, 0, 0), "Table": (.8, 0, .8), "Algorithm": (.8, .4, 0), "Equation": (0, 0, 1),
               "Section": (0, .6, .7), "Statement": (.5, .3, 0)}
    pages = collections.defaultdict(list)
    for kind, name, page, _, box, _ in rows["T"]:
        pages[int(page)].append((kind, name, floats(box)))
    os.makedirs(folder, exist_ok=True)
    for number, targets in pages.items():
        page = doc[number]
        page.remove_rotation()
        for kind, name, box in targets:
            page.draw_rect(pymupdf.Rect(box), color=colours[kind], width=1)
            page.insert_text((box[0], box[1] + 5), f"{kind} {name}", fontsize=6, color=colours[kind])
        page.get_pixmap(dpi=80).save(os.path.join(folder, f"{stem}-{number + 1}.png"))


def table(count):
    names = ["mentions", "linked", "right", "wrong", "none", "missed", "bad link", "found, no link"]
    print(f"    {'':10}" + "".join(f"{n:>10}" for n in names[:-1]) + "   precision  recall   found without a link")
    for kind in KINDS + ["other"]:
        c = count.get(kind)
        if c:
            known, whole = c["right"] + c["wrong"], c["linked"] + c["missed"] - c["bad link"]
            print(f"    {kind:10}" + "".join(f"{c[n]:10}" for n in names[:-1])
                  + (f"{100 * c['right'] / known:11.1f}%" if known else f"{'-':>12}")
                  + (f"{100 * c['right'] / whole:7.1f}%" if whole else f"{'-':>8}") + f"{c['found, no link']:10}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--show", type=int, default=0)
    parser.add_argument("--boxes")
    parser.add_argument("reader")
    parser.add_argument("files", nargs="+")
    args = parser.parse_args()
    total = collections.defaultdict(collections.Counter)
    for path in args.files:
        print(os.path.basename(path))
        doc, rows, count = check(args.reader, path, args.show)
        table(count)
        for kind, c in count.items():
            total[kind] += c
        if args.boxes:
            draw(doc, rows, args.boxes)
    print("all")
    table(total)


if __name__ == "__main__":
    main()
