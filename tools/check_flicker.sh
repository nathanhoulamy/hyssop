#!/bin/sh
# Zooms, pinches, jumps, goes to other tabs, changes the colours and the width of the window as fast as a person can, and counts the
# frames in which a page is missing or only partly there: tools/check_flicker.sh FILE.pdf..., with HYSSOP=PROGRAM for another one than build/hyssop
# Each file is read in its own colours and in a dark theme, and then all of them in tabs. No window is shown. The letters are
# explained in app/flicker.blood.
set -eu
[ $# -gt 0 ] || { echo "usage: tools/check_flicker.sh FILE.pdf..." >&2; exit 2; }
hyssop=${HYSSOP:-$(cd "$(dirname "$0")/.." && pwd)/build/hyssop}
export HYSSOP_DEFAULTS=org.hyssop.Hyssop.check$$
work=$(mktemp -d)
export XDG_CONFIG_HOME="$work"
clean() {
    rm -rf "$work"
    # an empty file stays after the first
    defaults delete "$HYSSOP_DEFAULTS" >/dev/null 2>&1 || true
    rm -f "${HOME:?}/Library/Preferences/${HYSSOP_DEFAULTS:?}.plist"
}
trap clean EXIT

defaults write "$HYSSOP_DEFAULTS" darkTheme Gruvbox
# every script begins on the first page
defaults write "$HYSSOP_DEFAULTS" opensWhereStopped 0
# and without the tabs of the run before
defaults write "$HYSSOP_DEFAULTS" reopensTabs 0
tab=$(printf '\356\200\211')
half_down=$(printf '\004')
f8=$(printf '\357\234\213')
wrong=0
try() {
    line=$("$hyssop" --flicker "$1" "$work/last.png" "$3" 2>&1 </dev/null | tail -1)
    echo "    $2: $line"
    case $line in *"missing 0, partly there 0;"*) ;; *) wrong=1 ;; esac
}
for file in "$@"; do
    for theme in light dark; do
        defaults write "$HYSSOP_DEFAULTS" theme "$theme"
        echo "$(basename "$file"), $theme"
        while IFS='|' read -r name script; do
            try "$file" "$name" "$script"
        done <<END
keys one by one|+.+.-.-.-.
keys held|++++++++++.------------------.++++++++----++++----.
Cmd with keys|↑↑↑↑.↓↓↓↓↓↓↓↓.
pinch|>>>>>>>>>>.<<<<<<<<<<<<<<<<<<<<.>>>>>><<<<>>>><<<<<.
while turning pages|$half_down$half_down$half_down+++$half_down$half_down----$half_down$half_down>>>$half_down<<<<<.
from the end|G.------.++++++.
colours|$f8.$f8$f8$f8+$f8--.
width of the window|[[[.]]]].[+]-[+.
narrow window|[[[[[.------.++++++.G.------.++++++.
jumps|G.gg.7G.G.4G.
jumps without a pause|7GGgg9G5Ggg.8G---.gg+++.
slides|gp.l.l.lll.hh.G.gg.7G.[[.]].gp.
slides without a pause|gp3lllhhG[l]h.7Ggg.
END
    done
done
if [ $# -gt 1 ]; then
    # all of them, up to nine: each is read somewhere, and then seen again after all the others
    all= visit= again=
    for file in "$@"; do
        [ ${#visit} -lt 36 ] || break
        all=$all:$file
        visit=${visit}5G.$tab
        again=$again.$tab
    done
    all=${all#:}
    for theme in light dark; do
        defaults write "$HYSSOP_DEFAULTS" theme "$theme"
        echo "in tabs, $theme"
        try "$1:$2" "zoomed one after the other" ".$tab.++$tab++$tab--$tab-$tab---$tab+++$tab.$tab."
        try "$1:$2" "to and fro" ".$tab.$tab$tab$tab$tab$tab$tab$tab$tab$half_down$tab$tab$half_down$tab$tab."
        try "$all" "not seen for a while" "$visit$again."
        try "$all" "quickly through all" "$visit$(echo "$again" | tr -d .).$f8$(echo "$again" | tr -d .)."
    done
fi
exit $wrong
