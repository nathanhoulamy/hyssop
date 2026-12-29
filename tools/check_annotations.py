"""Checks annotations and saving on copies of real PDFs, with other PDF libraries as judges.

    python3 -I tools/check_annotations.py build/hyssop WORK_FOLDER FILE.pdf...

It needs pymupdf, pypdfium2, pikepdf and numpy. The files given are only read; all the work is done on copies in WORK_FOLDER.
For each file, for one that it makes with annotations of another program, and for turned, cropped and scaled variants of the
smallest: add, then change and delete, then delete the rest, each with a save of its own. After each save the bytes before it must
still be there, the libraries must open the file without a complaint that they did not have before and see the same annotations,
every object of the file must be what it was, and the pages must look the same outside of the annotations. Those that a file
brings are changed and deleted too, on a copy. Then the reader is killed at random moments of a save, it meets links, read-only
files and folders, full disks and files it must refuse, and at last all of this once more for copies. With KILLS=0 only the first
part is done.

The other libraries have no sandbox of their own: only for files that we trust.
"""
import hashlib, json, os, random, re, shutil, signal, stat, struct, subprocess, sys, time
from pathlib import Path
import numpy, pikepdf, pymupdf, pypdfium2

READER = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else ""
KILLS = int(os.environ.get("KILLS", "400"))
# what the reader lists; the other annotations of a page stay as they are
KINDS = {"Highlight": "Highlight", "Underline": "Underline", "StrikeOut": "StrikeOut", "Squiggly": "Squiggly", "Text": "Note", "FreeText": "FreeText"}
WORDS = "na\u00efve \u03bb \U0001d53d (a) \\"
pymupdf.TOOLS.mupdf_display_errors(False)
failures = 0


def check(true, what):
    global failures
    if not true:
        failures += 1
        print("  FAILED:", what)


def ask_reader(words, given=b""):
    done = subprocess.run([READER, *map(str, words)], input=given, capture_output=True)
    return done.returncode, done.stdout, done.stderr


def save(path, steps, *copy):
    """The exit code, what the reader said, and the seconds that it took. With `copy` the changes go into that file instead."""
    start = time.perf_counter()
    code, _, said = ask_reader(["--annotate", path, *copy], json.dumps({"steps": steps}).encode())
    return code, said.decode().strip(), time.perf_counter() - start


def annotations(path, page):
    code, said, _ = ask_reader(["--annotations", path, page])
    return json.loads(said) if code == 0 else None


def area(left, top, right, bottom):
    return {"left": left, "top": top, "right": right, "bottom": bottom}


def quad(left, top, right, bottom):
    return {"top_left": {"x": left, "y": top}, "top_right": {"x": right, "y": top}, "bottom_left": {"x": left, "y": bottom}, "bottom_right": {"x": right, "y": bottom}}


def highlight(serial, x, y):
    return {"id": {"New": {"serial": serial}}, "kind": "Highlight", "box": area(x, y, x + 120, y + 24), "quads": [quad(x, y, x + 120, y + 12), quad(x, y + 11, x + 60, y + 24)],
            "color": {"red": 1, "green": 0.8, "blue": 0.2}, "contents": WORDS, "author": "tester", "created": 1700000000, "modified": 1700000000}


def note(serial, x, y):
    return {"id": {"New": {"serial": serial}}, "kind": "Note", "box": area(x, y, x + 20, y + 20), "color": {"red": 1, "green": 1, "blue": 0}, "contents": WORDS, "author": "", "created": 1700000000, "modified": 1700000000}


def size_shown(page):
    """The width and height of a page as displayed, in points, and the points in a unit of the file."""
    kind, unit = page.parent.xref_get_key(page.xref, "UserUnit")
    return page.rect.width, page.rect.height, float(unit) if kind in ("int", "float") else 1.0


def scale(page):
    """Pixels for each point, so that a map and a page of the size of a stamp have pictures of the same size."""
    return 1200 / max(page.width, page.height)


def pictures(path, pages, marked=()):
    """Each page as MuPDF and as PDFium draw it. The `marked` ones get a highlight that MuPDF makes itself, out of sight: when anything on a
    page multiplies, MuPDF rounds all the colours of it in another way, so this is what our pages have to be compared with."""
    with pymupdf.open(path) as d:
        out = {}
        for n in pages:
            if n in marked:
                d[n].add_highlight_annot(pymupdf.Rect(-60, -60, -50, -50))
            p = d[n].get_pixmap(matrix=pymupdf.Matrix(scale(d[n].rect), scale(d[n].rect)), alpha=False)
            out["MuPDF", n] = numpy.frombuffer(p.samples, numpy.uint8).reshape(p.height, p.stride)[:, : p.width * 3].reshape(p.height, p.width, 3).copy()
    try:
        d = pypdfium2.PdfDocument(path)
    except pypdfium2.PdfiumError:
        return out
    d.init_forms()
    for n in pages:
        out["PDFium", n] = d[n].render(scale=scale(pymupdf.Rect(0, 0, *d[n].get_size()))).to_numpy().copy()
    d.close()
    return out


def compare(before, after, sizes, boxes, name):
    """What changed must lie in the boxes, and something must have changed in each that can be seen: not in the dark, where a
    highlight makes no difference, nor under a field, as the libraries draw these last."""
    for (who, n), old in before.items():
        new = after[who, n]
        if old.shape != new.shape:
            check(False, f"{name}: {who} gives page {n} another size")
            continue
        changed = (old != new).any(axis=2)
        rest = changed.copy()
        for b in boxes.get(n, []):
            sx, sy = old.shape[1] / sizes[n][0], old.shape[0] / sizes[n][1]
            if who == "MuPDF" and b["right"] - b["left"] < 21:  # it draws every note 20 units of the file wide, not points
                b = {**b, "right": b["left"] + 20 * sizes[n][2], "bottom": b["top"] + 20 * sizes[n][2]}
            rows, columns = slice(max(0, int(b["top"] * sy) - 3), max(0, int(b["bottom"] * sy) + 4)), slice(max(0, int(b["left"] * sx) - 3), max(0, int(b["right"] * sx) + 4))
            under = [f for f in sizes[n][3] if f[0] < b["right"] and f[2] > b["left"] and f[1] < b["bottom"] and f[3] > b["top"]]
            if old[rows, columns].size and old[rows, columns].min(axis=2).max() > 60 and not under:
                check(changed[rows, columns].any(), f"{name}: {who} shows nothing at {b} of page {n}")
            rest[rows, columns] = False
        check(not rest.any(), f"{name}: {who} draws {int(rest.sum())} pixels of page {n} differently outside of the annotations")


def complaints(path):
    """What the libraries have to say about a file: MuPDF that it repairs it, PDFium that it does not open it, and the warnings
    and the failure of qpdf."""
    said = set()
    with pymupdf.open(path) as d:
        if d.is_repaired:
            said.add("MuPDF repairs it")
    try:
        pypdfium2.PdfDocument(path).close()
    except pypdfium2.PdfiumError:
        said.add("PDFium does not open it")
    try:
        with pikepdf.open(path, attempt_recovery=False, inherit_page_attributes=False) as d:
            list(leaves(d.Root.Pages, set()))
            # without the places, which are others after an update
            said |= {re.sub(r"\d+", "N", str(w).split(": ", 1)[-1]) for w in d.get_warnings()}
    except (pikepdf.PdfError, AttributeError, TypeError) as e:
        said.add("qpdf does not open it")
    return said


def contents_of(path, pages):
    """The kind and the text of the annotations of each page that a reader lists, as MuPDF finds them."""
    with pymupdf.open(path) as d:
        return {n: sorted((KINDS[a.type[1]], a.info["content"]) for a in d[n].annots() or [] if a.type[1] in KINDS) for n in pages}


def judge(path, before, old, expected, name):
    """The update is an addition, others read the file as before, and find on each page as many more annotations as we expect."""
    data = path.read_bytes()
    check(data.startswith(before) and len(data) > len(before), f"{name}: the old bytes are not all there")
    said = complaints(path)
    check(said <= old["said"], f"{name}: others say {said - old['said']}, which they did not about the original")
    with pymupdf.open(path) as d:
        check(len(d) == old["count"], f"{name}: MuPDF counts {len(d)} pages, not {old['count']}")
    found = contents_of(path, expected)
    for n, contents in expected.items():
        check(found[n] == sorted(old["there"][n] + contents), f"{name}: MuPDF finds other annotations on page {n}")
        ours = annotations(path, n)
        check(ours is not None and sorted((a["kind"], a["contents"]) for a in ours) == sorted(old["ours"][n] + contents), f"{name}: we read other annotations on page {n}")
    if old["objects"]:
        untouched(old["objects"], objects(path, expected), name)
    check(not leftovers(path.parent), f"{name}: something is left beside the file")
    return data


def written(o, as_reference=False):
    """An object as text. `as_reference` gives one that is an object of its own by its number."""
    if as_reference and o.is_indirect:
        return "%d %d R" % o.objgen
    if isinstance(o, pikepdf.Stream):
        return o.stream_dict.unparse(), hashlib.sha256(o.read_raw_bytes()).digest()
    # 1.50 is 1.5
    text = o.unparse(resolved=o.is_indirect) if isinstance(o, pikepdf.Object) else str(o).encode()
    return re.sub(rb"[+-]?(\d+\.\d*|\.\d+)", lambda m: b"%r" % float(m[0]), text)


def leaves(node, seen):
    """The pages under a node. `Pdf.pages` would write into the pages what they inherit."""
    if node.objgen in seen:
        return
    seen.add(node.objgen)
    if "/Kids" not in node:
        yield node
    else:
        for kid in node.Kids:
            yield from leaves(kid, seen)


def objects(path, pages):
    """Everything in a file: the objects as they are written, but for the pages with annotations, of which the entries and the items
    of the list are apart. And what the trailer leads to."""
    with pikepdf.open(path, attempt_recovery=False, inherit_page_attributes=False) as d:
        apart, out = set(), {}
        found = list(leaves(d.Root.Pages, set()))
        for n in pages:
            page = found[n]
            listed = page.get("/Annots")
            apart |= {o.objgen for o in (page, listed) if isinstance(o, pikepdf.Object) and o.is_indirect}
            out["page", n] = {k: written(v) for k, v in page.items() if k != "/Annots"}
            out["list", n] = [written(a, a.is_indirect) for a in listed or []] if isinstance(listed, pikepdf.Array) else []
        for o in d.objects:
            table = isinstance(o, pikepdf.Stream) and o.stream_dict.get("/Type") == "/XRef"
            if isinstance(o, pikepdf.Object) and o.is_indirect and o.objgen not in apart and not table:
                out[o.objgen] = written(o)
        out["trailer"] = {k: written(d.trailer[k], True) for k in ("/Root", "/Info") if k in d.trailer}
        return out


def untouched(old, new, name, but=()):
    """Every object that the file had is still what it was, but for those that were meant."""
    for key, was in old.items():
        now = new.get(key)
        if key[0] == "list":
            now = [a for a in now or [] if a in was]
        check(now == was or key in but, f"{name}: {key} is not what it was: {str(was)[:200]} is {str(now)[:200]}")


def leftovers(folder):
    return list(folder.glob(".saving-*"))


def journey(path, name):
    original = path.read_bytes()
    with pymupdf.open(path) as d:
        count = len(d)
        pages = sorted({0, count // 2, count - 1})
        look = sorted({*pages, min(1, count - 1)})
        sizes = {n: (*size_shown(d[n]), [tuple(w.rect * d[n].rotation_matrix) for w in d[n].widgets() or []]) for n in look}
    known = {n: annotations(path, n) or [] for n in pages}
    old = {"count": count, "said": complaints(path), "there": contents_of(path, pages), "ours": {n: [(a["kind"], a["contents"]) for a in known[n]] for n in pages}}
    old["objects"] = {} if "qpdf does not open it" in old["said"] else objects(path, pages)
    clean, marked = pictures(path, look), pictures(path, look, pages)

    steps, boxes = [], {}
    for n in pages:
        w, h = sizes[n][:2]
        # a small page has them at its left edge
        x = [max(0, min(w * part, w - 120)) for part in (0.3, 0.1, 0.5, 0.2)]
        new = [highlight(1, x[0], h * 0.4), note(2, x[1], h * 0.1), highlight(3, x[2], h * 0.8), {**highlight(4, x[3], h * 0.6), "contents": ""}]
        steps += [{"Add": {"page": n, "annotation": a}} for a in new]
        boxes[n] = [a["box"] for a in new]
    code, said, first = save(path, steps)
    check(code == 0, f"{name}: the first save says {said}")
    if code:
        check(path.read_bytes() == original and not leftovers(path.parent), f"{name}: it is refused, and still something was written")
        return said
    added = [("Highlight", WORDS), ("Note", WORDS), ("Highlight", WORDS), ("Highlight", "")]
    one = judge(path, original, old, {n: added for n in pages}, f"{name}, added")
    compare(marked, pictures(path, look), sizes, boxes, f"{name}, added")

    steps, left, mine = [], {}, {}
    for n in pages:
        w, h = sizes[n][:2]
        ids = [a["id"] for a in known[n]]
        mine[n] = [a for a in annotations(path, n) if a["id"] not in ids]
        check([(a["kind"], a["contents"]) for a in mine[n]] == added, f"{name}: other kinds come back")
        for a, b in zip(mine[n], boxes[n]):
            check(all(abs(a["box"][side] - b[side]) < 0.02 for side in b), f"{name}: {b} comes back as {a['box']}")
        changed = {**mine[n][0], "contents": "changed", "color": {"red": 0, "green": 1, "blue": 0}, "modified": 1700000100}
        x, y = min(200, w / 2), min(200, h / 2)
        moved = {**mine[n][1], "box": area(x, y, x + 20, y + 20)}
        steps += [{"Replace": {"page": n, "annotation": changed}}, {"Replace": {"page": n, "annotation": moved}}, *({"Delete": {"page": n, "id": a["id"]}} for a in mine[n][2:])]
        left[n] = [changed["box"], moved["box"]]
    code, said, second = save(path, steps)
    check(code == 0, f"{name}: the second save says {said}")
    two = judge(path, one, old, {n: [("Highlight", "changed"), ("Note", WORDS)] for n in pages}, f"{name}, changed")
    compare(marked, pictures(path, look), sizes, left, f"{name}, changed")

    code, said, third = save(path, [{"Delete": {"page": n, "id": a["id"]}} for n in pages for a in mine[n][:2]])
    check(code == 0, f"{name}: the third save says {said}")
    judge(path, two, old, {n: [] for n in pages}, f"{name}, deleted")
    compare(clean, pictures(path, look), sizes, {}, f"{name}, deleted")
    print(f"  {name}: {len(original) / 1e6:.1f} MB, {count} pages, saves took {first * 1000:.0f}, {second * 1000:.0f} and {third * 1000:.0f} ms, the first added {len(one) - len(original)} bytes")
    path.write_bytes(original)
    if any(known.values()):
        brought(path, known, old, name)


def brought(path, known, old, name):
    """Annotations of others: a new text and a new colour change nothing else of them, and one that is deleted takes only what belongs to it."""
    before = path.read_bytes()
    steps, ids = [], {n: [a["id"] for a in known[n]] for n in known}
    for n, all in known.items():
        steps += [{"Replace": {"page": n, "annotation": {**a, "contents": WORDS, **({"color": {"red": 0, "green": 1, "blue": 0}} if i % 2 else {})}}} for i, a in enumerate(all)]
    code, said, _ = save(path, steps)
    check(code == 0, f"{name}: the annotations that it brings cannot be changed: {said}")
    if code:
        return
    check(path.read_bytes().startswith(before) and complaints(path) <= old["said"], f"{name}: after changing the annotations that it brings, others say {complaints(path)}")
    for n, all in known.items():
        now = annotations(path, n)
        check([(a["kind"], a["contents"]) for a in now] == [(a["kind"], WORDS) for a in all], f"{name}: changing the annotations that it brings gives others on page {n}")
        for a, b in zip(all, now):
            check(all_near(a["box"], b["box"]) and a["author"] == b["author"] and a["created"] == b["created"], f"{name}: {a} is {b} after a change of its text")
    if not old["objects"]:
        return
    meant = {tuple(i["Saved"].values()) for all in ids.values() for i in all if "Saved" in i}
    untouched({k: v for k, v in old["objects"].items() if k[0] != "list"}, objects(path, known), f"{name}, those that it brings changed", meant)
    path.write_bytes(before)
    code, said, _ = save(path, [{"Delete": {"page": n, "id": i}} for n in ids for i in ids[n][:1]])
    check(code == 0, f"{name}: the annotations that it brings cannot be deleted: {said}")
    if code == 0:
        check(path.read_bytes().startswith(before) and complaints(path) <= old["said"], f"{name}: after deleting one that it brings, others say {complaints(path)}")
        untouched({k: v for k, v in old["objects"].items() if k[0] != "list"}, objects(path, known), f"{name}, one that it brings deleted")
        for n in ids:
            left = [a["contents"] for a in known[n] if a["id"] != ids[n][0] and a["answers"] is None] if ids[n] else []
            now = [a["contents"] for a in annotations(path, n) if a["answers"] is None]
            check(now == left, f"{name}: deleting one of page {n} takes others too")
    path.write_bytes(before)


def all_near(a, b):
    return all(abs(a[side] - b[side]) < 0.05 for side in a)


def annotated(path):
    """A document with annotations of all kinds by another program, one of them in the list itself, a field, a link, and references to
    objects that are not there, whose numbers come right after the last one."""
    with pymupdf.open() as d:
        for _ in range(2):
            page = d.new_page()
            for i in range(40):
                page.insert_text((60, 60 + i * 18), f"Line {i} has words that somebody has marked before us.")
        for i, mark in enumerate((page.add_highlight_annot, page.add_underline_annot, page.add_strikeout_annot, page.add_squiggly_annot)):
            mark(page.search_for(f"Line {i} has words")[0]).set_info(content=f"about {i}", title="Somebody")
        page.add_text_annot((400, 60), "a note").set_popup(pymupdf.Rect(400, 80, 560, 140))
        page.add_freetext_annot(pymupdf.Rect(400, 150, 560, 180), "free text")
        page.add_rect_annot(pymupdf.Rect(400, 200, 460, 230))
        page.add_circle_annot(pymupdf.Rect(480, 200, 560, 230))
        page.add_line_annot((400, 250), (560, 270))
        page.add_ink_annot([[(400, 290), (440, 320), (560, 300)]])
        page.add_polygon_annot([(400, 340), (460, 350), (430, 380)])
        field = pymupdf.Widget()
        field.field_type, field.field_name, field.field_value = pymupdf.PDF_WIDGET_TYPE_TEXT, "name", "typed"
        field.rect, field.fill_color = pymupdf.Rect(400, 400, 560, 430), (0.9, 0.9, 1)
        page.add_widget(field)
        page.insert_link({"kind": pymupdf.LINK_URI, "from": pymupdf.Rect(60, 700, 200, 715), "uri": "https://example.org/"})
        kind, listed = d.xref_get_key(page.xref, "Annots")
        last = d.xref_length()
        inline = f"<</Type/Annot/Subtype/Highlight/Rect[60 300 200 320]/QuadPoints[60 320 200 320 60 300 200 300]/C[0 1 1]/Contents(in the list)/Mine<</Lost {last + 1} 0 R>>>>"
        d.xref_set_key(page.xref, "Annots", listed[:-1] + inline + "]")
        d.xref_set_key(page.xref, "Lost", f"[{last} 0 R {last + 2} 0 R]")
        d.save(path)


def variants(file, folder):
    """Copies with what the originals lack: turned, cropped and scaled pages, annotations of another program, object streams."""
    for turn, streams in ((90, 0), (180, 1), (270, 1)):
        path = folder / f"{file.stem}-turned-{turn}.pdf"
        with pymupdf.open(file) as d:
            if len(d) > 100:
                d.select(range(20))
            for n in {0, len(d) // 2, len(d) - 1}:
                p = d[n]
                box = p.mediabox
                p.set_cropbox(pymupdf.Rect(30, 50, box.width - 20, box.height - 10))
                p.set_rotation(turn)
                d.xref_set_key(p.xref, "UserUnit", "1.5")
                p.add_highlight_annot(pymupdf.Rect(100, 120, 200, 130).quad).set_info(content="from MuPDF")
            d.save(path, garbage=3, use_objstms=streams)
        yield path


def killed(file, folder, kills):
    """Kills the reader at random moments of a save. The file must be the old one or the new one, to the last byte."""
    path = folder / file.name
    shutil.copyfile(file, path)
    old = path.read_bytes()
    steps = [{"Add": {"page": 0, "annotation": highlight(i, 50, 60 + i % 600)}} for i in range(200)]
    code, said, _ = save(path, steps)
    check(code == 0, f"{file.name}: the save says {said}")
    new = path.read_bytes()
    asked = json.dumps({"steps": steps}).encode()
    (folder / "asked").write_bytes(asked)
    took = []
    for _ in range(5):
        shutil.copyfile(file, path)
        took.append(save(path, steps)[2])
    usual = sorted(took)[2]
    seen = {"old": 0, "new": 0, "a copy left": 0, "finished": 0}
    path.write_bytes(old)
    for i in range(kills):
        # half of them near the end, where the files are written
        wait = random.uniform(0, usual * 1.1) if i % 2 else random.uniform(usual * 0.7, usual * 1.05)
        with open(folder / "asked", "rb") as f:
            p = subprocess.Popen([READER, "--annotate", str(path)], stdin=f, stderr=subprocess.DEVNULL)
        time.sleep(wait)
        p.send_signal(signal.SIGKILL)
        seen["finished"] += p.wait() == 0
        seen["a copy left"] += bool(leftovers(folder))
        now = path.read_bytes()
        check(now in (old, new), f"{file.name}: kill {i} after {wait * 1000:.1f} ms leaves something else")
        seen["new" if now == new else "old"] += 1
        if now != old:
            path.write_bytes(old)
    code, said, _ = save(path, steps)
    check(code == 0 and path.read_bytes() == new and not leftovers(folder), f"{file.name}: the save after the kills says {said}")
    print(f"  {file.name}: {kills} kills in saves of {usual * 1000:.0f} ms:", ", ".join(f"{v} {k}" for k, v in seen.items()))


def refuses(path, steps, word, name):
    before = path.read_bytes()
    code, said, _ = save(path, steps)
    check(code == 1 and word in said, f"{name}: expected {word}, got {code} {said}")
    check(path.read_bytes() == before and not leftovers(path.parent), f"{name}: something was written")
    print(f"  {name}: {said}")


def places(file, folder):
    """Links, permissions, attributes, folders and disks."""
    steps = [{"Add": {"page": 0, "annotation": note(1, 50, 50)}}]

    def fresh(name):
        path = folder / name
        path.parent.mkdir(exist_ok=True)
        shutil.copyfile(file, path)
        return path

    path = fresh("kept/a.pdf")
    path.chmod(0o640)
    subprocess.run(["xattr", "-w", "org.example.tag", "kept", path], check=True)
    subprocess.run(["chmod", "+a", "everyone deny delete_child", path], check=False, capture_output=True)
    rules = lambda: subprocess.run(["ls", "-le", path], capture_output=True, text=True).stdout.splitlines()[1:]
    born, listed = path.stat().st_birthtime, rules()
    check(save(path, steps)[0] == 0, "a file with attributes does not save")
    value = subprocess.run(["xattr", "-p", "org.example.tag", path], capture_output=True, text=True).stdout.strip()
    check(stat.S_IMODE(path.stat().st_mode) == 0o640 and value == "kept" and path.stat().st_birthtime == born and rules() == listed, "permissions, attributes, rules or the date of creation are lost")

    path = fresh("linked/real.pdf")
    link = folder / "link.pdf"
    link.unlink(missing_ok=True)
    link.symlink_to("linked/real.pdf")
    before = path.stat().st_size
    check(save(link, steps)[0] == 0 and link.is_symlink() and path.stat().st_size > before, "a link is not followed")

    long = fresh("long/" + "\u03bb" * 120 + ".pdf")
    check(save(long, steps)[0] == 0, "a long name does not save")

    path = fresh("read-only/a.pdf")
    path.chmod(0o444)
    refuses(path, steps, "ReadOnly", "a read-only file")
    path = fresh("locked/a.pdf")
    subprocess.run(["chflags", "uchg", path], check=True)
    refuses(path, steps, "ReadOnly", "a locked file")
    subprocess.run(["chflags", "nouchg", path], check=True)
    path = fresh("read-only-folder/a.pdf")
    path.parent.chmod(0o555)
    refuses(path, steps, "FolderReadOnly", "a read-only folder")
    path.parent.chmod(0o755)

    path = folder / "encrypted.pdf"
    with pymupdf.open(file) as d:
        d.save(path, encryption=pymupdf.PDF_ENCRYPT_AES_256, owner_pw="owner", user_pw="")
    refuses(path, steps, "Encrypted", "an encrypted file")
    path = folder / "damaged.pdf"
    data = file.read_bytes()
    path.write_bytes(data[: len(data) * 9 // 10])
    refuses(path, steps, "Damaged", "a file cut short")
    path = folder / "nonsense.pdf"
    path.write_bytes(b"nothing to see")
    refuses(path, steps, "Refused", "a file that is no PDF")

    for kind in ("APFS", "HFS+"):
        image, disk = folder / f"disk-{kind[:4]}", folder / "disk"
        megabytes = 4 + 2 * len(data) // 2**20
        subprocess.run(["hdiutil", "create", "-quiet", "-size", f"{max(megabytes, 12)}m", "-fs", kind, "-volname", "check", image], check=True)
        disk.mkdir(exist_ok=True)
        subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", disk, f"{image}.dmg"], check=True)
        try:
            path = disk / "a.pdf"
            shutil.copyfile(file, path)
            code, said, _ = save(path, steps)
            check(code == 0 and path.read_bytes().startswith(data), f"a save on {kind} says {said}")
            with open(disk / "rest", "wb", buffering=0) as f:
                for size in (2**16, 2**12, 512):
                    try:
                        while f.write(bytes(size)):
                            pass
                    except OSError:
                        pass
            refuses(path, [{"Add": {"page": 0, "annotation": highlight(i, 50, 50)}} for i in range(300)], "DiskFull", f"a full disk with {kind}")
            os.remove(disk / "rest")
            check(save(path, steps)[0] == 0, f"with room again on {kind} it still does not save")
        finally:
            subprocess.run(["hdiutil", "detach", "-quiet", "-force", disk], check=True)


def full_disk(folder, megabytes):
    """A disk without room, for as long as the block lasts."""
    image, disk = folder / "disk-of-copies", folder / "disk-of-copies-is-here"
    subprocess.run(["hdiutil", "create", "-quiet", "-size", f"{max(megabytes, 12)}m", "-fs", "APFS", "-volname", "check", image], check=True)
    disk.mkdir()
    subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", disk, f"{image}.dmg"], check=True)
    try:
        with open(disk / "rest", "wb", buffering=0) as f:
            for size in (2**16, 2**12, 512):
                try:
                    while f.write(bytes(size)):
                        pass
                except OSError:
                    pass
        yield disk
    finally:
        subprocess.run(["hdiutil", "detach", "-quiet", "-force", disk], check=True)


def copies(file, folder, kills):
    """Copies with changes that are not saved: the copy is what a save would have made, and the document stays as it was."""
    path, copy = folder / "document.pdf", folder / "copy.pdf"
    shutil.copyfile(file, path)
    before = path.read_bytes()
    steps = [{"Add": {"page": 0, "annotation": highlight(i, 50, 60 + i % 600)}} for i in range(200)]
    with pymupdf.open(path) as d:
        count = len(d)
    old = {"count": count, "said": complaints(path), "there": contents_of(path, [0]), "ours": {0: [(a["kind"], a["contents"]) for a in annotations(path, 0)]}, "objects": objects(path, [0])}

    def refused(source, to, changes, word, name):
        code, said, _ = save(source, changes, to)
        check(code == 1 and word in said, f"{name}: expected {word}, got {code} {said}")
        print(f"  {name}: {said}")

    code, said, took = save(path, steps, copy)
    check(code == 0, f"a copy says {said}")
    whole = judge(copy, before, old, {0: [("Highlight", WORDS)] * 200}, "a copy")
    refused(path, copy, steps, "There", "a copy over another file")
    refused(path, path, steps, "Itself", "a copy over the document")
    refused(path, folder / "nowhere/copy.pdf", steps, "NoFolder", "a copy into no folder")
    check(copy.read_bytes() == whole, "a refused copy has written something")
    seen = {"none": 0, "whole": 0}
    (folder / "asked").write_text(json.dumps({"steps": steps}))
    for i in range(kills):
        copy.unlink(missing_ok=True)
        with open(folder / "asked", "rb") as f:
            p = subprocess.Popen([READER, "--annotate", str(path), str(copy)], stdin=f, stderr=subprocess.DEVNULL)
        time.sleep(random.uniform(0, took * 1.1) if i % 2 else random.uniform(took * 0.6, took * 1.05))
        p.send_signal(signal.SIGKILL)
        p.wait()
        check(not copy.exists() or copy.read_bytes() == whole, f"kill {i} leaves half a copy")
        seen["whole" if copy.exists() else "none"] += 1
    copy.unlink(missing_ok=True)
    check(save(path, steps, copy)[0] == 0 and copy.read_bytes() == whole and not leftovers(folder), "the copy after the kills is not right")
    print(f"  {kills} kills in copies of {took * 1000:.0f} ms:", ", ".join(f"{v} {k}" for k, v in seen.items()))

    # without changes a copy is only bytes, also of what cannot be saved
    locked = folder / "locked.pdf"
    with pymupdf.open(file) as d:
        d.save(locked, encryption=pymupdf.PDF_ENCRYPT_AES_256, owner_pw="owner", user_pw="")
    damaged = folder / "cut.pdf"
    damaged.write_bytes(before[: len(before) * 9 // 10])
    for source, word in ((locked, "Encrypted"), (damaged, "Damaged")):
        to = folder / f"copy of {source.name}"
        refused(source, to, steps, word, f"a copy of a file that is {word.lower()}, with changes")
        check(not to.exists() and save(source, [], to)[0] == 0 and to.read_bytes() == source.read_bytes(), f"{source.name} is not copied as it is")
    path.chmod(0o444)
    subprocess.run(["chflags", "uchg", path], check=True)
    to = folder / "copy of a locked file.pdf"
    check(save(path, steps, to)[0] == 0 and to.read_bytes() == whole and os.access(to, os.W_OK), "a locked file has no copy, or one that is locked too")
    subprocess.run(["chflags", "nouchg", path], check=True)

    closed = folder / "closed"
    closed.mkdir()
    closed.chmod(0o555)
    refused(path, closed / "copy.pdf", steps, "FolderReadOnly", "a copy into a folder that cannot be written")
    closed.chmod(0o755)
    check(not list(closed.iterdir()), "something is in the folder that cannot be written")
    for disk in full_disk(folder, 4):
        refused(path, disk / "copy.pdf", steps, "DiskFull", "a copy to a full disk")
        check(not (disk / "copy.pdf").exists() and not leftovers(disk), "something of the copy is on the full disk")
    check(path.read_bytes() == before, "a copy has changed the document")


def inherits(file, folder):
    """What the window has open for writing must not stay open in the engine."""
    with open(folder / "of-the-window", "w+b") as own:
        engine = subprocess.Popen([READER, "--engine", str(file)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, pass_fds=[own.fileno()])
        # the pages: by the time that they come, it has given up all that it does not need
        engine.stdin.write(struct.pack("<6I", 1, 0, 0, 0, 0, 0))
        engine.stdin.flush()
        engine.stdout.read(28)
        seen = subprocess.run(["lsof", "-a", "-p", str(engine.pid), "-d", "3-999", "-Fn"], capture_output=True, text=True).stdout
        check("of-the-window" not in seen, f"the engine keeps files of the window open: {seen.split()}")
        engine.kill()
        engine.communicate()


def main():
    work, files = Path(sys.argv[2]).resolve() / "annotations", [Path(f).resolve() for f in sys.argv[3:]]
    sums = {f: hashlib.sha256(f.read_bytes()).digest() for f in files}
    shutil.rmtree(work, ignore_errors=True)
    for part in ("files", "kills", "places", "copies"):
        (work / part).mkdir(parents=True)
    print("add, change, delete:")
    annotated(work / "annotated.pdf")
    files.append(work / "annotated.pdf")
    for f in files:
        shutil.copyfile(f, work / "files" / f.name)
        journey(work / "files" / f.name, f.name)
    small = sorted(files, key=lambda f: f.stat().st_size)
    for f in small[:4]:
        for v in variants(f, work / "files"):
            journey(v, v.name)
    if KILLS:
        print("kill:")
        killed(small[0], work / "kills", KILLS)
        if len(small) > 1:
            killed(small[-1], work / "kills", KILLS // 4)
        print("places:")
        places(small[0], work / "places")
        inherits(small[0], work / "places")
        print("copies:")
        copies(small[0], work / "copies", KILLS // 2)
    check(all(hashlib.sha256(f.read_bytes()).digest() == was for f, was in sums.items()), "an original was changed")
    print("all good" if failures == 0 else f"{failures} failures")
    sys.exit(failures != 0)


if __name__ == "__main__":
    main()
