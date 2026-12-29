#!/bin/sh
# Draws the panes of the settings, light and dark, and tries their controls: tools/check_settings.sh FOLDER
# No window is shown. It uses an application of its own and a domain of its own, and leaves nothing behind but the pictures.
set -eu
[ $# -eq 1 ] || { echo "usage: tools/check_settings.sh FOLDER" >&2; exit 2; }
mkdir -p "$1"
out=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
domain=org.hyssop.Hyssop.check$$
work=$(mktemp -d)
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
clean() {
    "$register" -u "$work/Check.app" >/dev/null 2>&1 || true
    rm -rf "$work"
    # an empty file stays after the first
    defaults delete "$domain" >/dev/null 2>&1 || true
    rm -f "${HOME:?}/Library/Preferences/${domain:?}.plist"
}
trap clean EXIT

app=$work/Check.app/Contents
mkdir -p "$app/MacOS" "$app/Resources/icons"
cp assets/icons/*.png "$app/Resources/icons"
sips -s format png --resampleHeightWidth 512 512 assets/icon.svg --out "$app/Resources/Hyssop.png" >/dev/null
plutil -create xml1 "$app/Info.plist"
plutil -insert CFBundleIdentifier -string "$domain" "$app/Info.plist"
plutil -insert CFBundleExecutable -string check "$app/Info.plist"
plutil -insert CFBundleIconFile -string Hyssop "$app/Info.plist"
clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter tools/check_settings.m -framework AppKit -framework UniformTypeIdentifiers -o "$app/MacOS/check"
"$app/MacOS/check" "$out" "$domain"
