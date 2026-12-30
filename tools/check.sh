#!/bin/sh
# Checks all that has to be right before a merge, one after the other: tools/check.sh
#     tools/check.sh NAME     after a small change: the first four, and the one with this name: cli, settings, copies, reload, menus,
#                             updates, annotations, flicker, scrolling or speed
#     tools/check.sh --all    before a release
# It says one line for each check, and what a check said only if it failed. The tests of vendor/, updates and annotations are left out
# while what they are about is as in the branch main; with --all they run too. No window is shown. It needs Blood, Xcode's command
# line tools and python3, and for the annotations JUDGES=PYTHON, one that has pymupdf, pypdfium2, pikepdf and numpy.
set -u
cd "$(dirname "$0")/.." || exit 2
only=${1:-}
case $only in '' | --all | cli | settings | copies | reload | menus | updates | annotations | flicker | scrolling | speed) ;;
    *) sed -n '2,5s/^# //p' "$0" >&2; exit 2 ;;
esac
PATH="$HOME/.blood/bin:$PATH"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM
wrong=0

# try NAME COMMAND...
try() {
    name=$1 began=$(date +%s) said=right
    shift
    "$@" >"$work/said" 2>&1 </dev/null || said=WRONG wrong=1
    echo "$said: $name, $(($(date +%s) - began)) s"
    [ $said = right ] || { cat "$work/said"; return 1; }
}

# Two documents of twelve pages: the first has so much on each that drawing it takes longer than a frame, the second is only text.
make_documents() {
    python3 - "$work/one.pdf" "$work/two.pdf" <<'END'
import sys
PAGES = 12
for path in sys.argv[1:]:
    objects = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Count %d/Kids[%s]>>" % (PAGES, b" ".join(b"%d 0 R" % (4 + 2 * n) for n in range(PAGES))),
               b"<</Type/Font/Subtype/Type1/BaseFont/Times-Roman>>"]
    for n in range(PAGES):
        lines = "".join(f"({path[-7:-4]}, page {n + 1}, line {i}: some words to be read, looked for and scrolled past, again and again) ' " for i in range(50))
        curves = "".join(f"{i % 7 / 7:.2f} .4 .6 RG 60 {90 + i % 40} m {i} 300 {612 - i} 20 550 {90 + i * 7 % 40} c S " for i in range(0, 600, 2) if path == sys.argv[1])
        drawing = f"{curves} BT /F 11 Tf 13 TL 60 760 Td {lines} ET".encode()
        objects += [b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Resources<</Font<</F 3 0 R>>>>/Contents %d 0 R>>" % (5 + 2 * n),
                    b"<</Length %d>>stream\n%s\nendstream" % (len(drawing), drawing)]
    data, places = b"%PDF-1.4\n", []
    for i, o in enumerate(objects):
        places.append(len(data))
        data += b"%d 0 obj%s endobj\n" % (i + 1, o)
    table = b"".join(b"%010d 00000 n \n" % p for p in places)
    with open(path, "wb") as f:
        f.write(data + b"xref\n0 %d\n0000000000 65535 f \n%strailer<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % (len(places) + 1, table, len(places) + 1, len(data)))
END
}

# due FILES...: whether one of them is not as in main
due() { [ "$only" = --all ] || ! git diff --quiet main -- "$@" || [ -n "$(git ls-files --others --exclude-standard -- "$@")" ]; }
# one NAME COMMAND...: tries it, unless it is another one that is wanted
one() { case $only in '' | --all | "$1") try "$@" ;; esac; }

tests=app
if due vendor; then tests=; fi

try "types and ownership" blood check --all-errors
try "lint" blood lint app
# some tests of vendor/ take long while the Mac has much else to do
try "tests${tests:+ of app/}" blood test $tests --timeout 300
try "the program" blood build reader.main -o build/hyssop && try "documents" make_documents || exit 1
one cli python3 tools/check_cli.py
one settings tools/check_settings.sh "$work/settings"
one copies python3 -I tools/check_copies.py "$work/two.pdf"
one reload python3 -I tools/check_reload.py
one menus python3 -I tools/check_menus.py "$work/two.pdf"
if [ "$only" = updates ] || due app/updates.* app/updates_from.h app/tabs.blood app/window.blood app/settings.m app/shell.m assets/Info.plist packaging tools/package.sh tools/disk_image.sh tools/check_updates.py tools/trial.py; then
    one updates python3 tools/check_updates.py "$work/two.pdf"
fi
if [ "$only" = annotations ] || due app/save.blood app/annotation*.blood app/signature.blood app/engine.blood vendor tools/check_annotations.py; then
    one annotations "${JUDGES:-python3}" -I tools/check_annotations.py build/hyssop "$work/judged" "$work/two.pdf" "$work/one.pdf"
fi
one flicker tools/check_flicker.sh "$work/one.pdf" "$work/two.pdf"
one scrolling python3 tools/check_scrolling.py "$work/one.pdf" "$work/two.pdf"
one speed python3 -I tools/check_speed.py "$work/one.pdf" "$work/two.pdf"
exit $wrong
