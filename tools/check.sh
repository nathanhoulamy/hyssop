#!/bin/sh
# Checks all that has to be right before a merge, one after the other: tools/check.sh
# It says one line for each check, and what a check said only if it failed. The tests of vendor/ and those of updating are left out
# while these are as in the branch main; with --all, before a release, they run too. No window is shown. It needs Blood, Xcode's
# command line tools and python3.
set -u
cd "$(dirname "$0")/.." || exit 2
case ${1:-} in '' | --all) ;; *) echo "usage: tools/check.sh [--all]" >&2; exit 2 ;; esac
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

tests=app
if [ "${1:-}" = --all ] || ! git diff --quiet main -- vendor; then tests=; fi
updates=
if [ "${1:-}" = --all ] || ! git diff --quiet main -- app/updates.m app/updates_from.h app/updates.blood tools/check_updates.py tools/trial.py; then updates=1; fi

try "types and ownership" blood check --all-errors
try "lint" blood lint app
# some tests of vendor/ take long while the Mac has much else to do
try "tests${tests:+ of app/}" blood test $tests --timeout 300
try "the program" blood build reader.main -o build/hyssop && make_documents && {
    try "command line" python3 tools/check_cli.py
    try "settings" tools/check_settings.sh "$work/settings"
    try "copies and printing" python3 -I tools/check_copies.py "$work/two.pdf"
    try "files that change" python3 -I tools/check_reload.py
    try "menus" python3 -I tools/check_menus.py "$work/two.pdf"
    [ -z "$updates" ] || try "updates" python3 tools/check_updates.py "$work/two.pdf"
    try "flicker" tools/check_flicker.sh "$work/one.pdf" "$work/two.pdf"
    try "scrolling" python3 tools/check_scrolling.py "$work/one.pdf" "$work/two.pdf"
    try "size, speed and rest" python3 -I tools/check_speed.py "$work/one.pdf" "$work/two.pdf"
}
exit $wrong
