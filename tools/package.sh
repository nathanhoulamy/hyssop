#!/bin/sh
# Builds build/Hyssop.app and checks that it needs nothing outside of itself: tools/package.sh
# With SIGN_AS='Hyssop Release' it is signed with our own certificate, by which copies that are installed know their updates. Without
# that it is signed without an identity, for this Mac, and cannot update itself. Either way a downloaded copy has to be allowed in the
# settings of macOS once, unless it is SIGN_AS='Developer ID Application: ...' of an account at Apple, and notarised. SIGN_FROM is the
# keychain for a trial, if not the usual one.
set -eu
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"

app=build/Hyssop.app
program=$app/Contents/MacOS/hyssop
resources=$app/Contents/Resources
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() { echo "package.sh: $*" >&2; exit 1; }

build_program() {
    blood pkg fetch </dev/null
    blood build reader.main -o "$program" </dev/null
}

write_info() {
    info=$app/Contents/Info.plist
    version=$(sed -n 's/^    version: "\([0-9.]*\)"$/\1/p' package.blood)
    [ -n "$version" ] || fail "no version in package.blood"
    oldest=$(otool -l "$program" | awk '$1 == "minos" { print $2; exit }')
    [ -n "$oldest" ] || fail "the program does not say which macOS it needs"
    cp assets/Info.plist "$info"
    plutil -insert CFBundleShortVersionString -string "$version" "$info"
    plutil -insert CFBundleVersion -string "$version" "$info"
    plutil -insert LSMinimumSystemVersion -string "$oldest" "$info"
}

# draw SOURCE PIXELS NAME
draw() { sips -s format png --resampleHeightWidth "$2" "$2" "assets/$1.svg" --out "$work/Hyssop.iconset/icon_$3.png" >/dev/null; }

make_icon() {
    mkdir "$work/Hyssop.iconset"
    draw icon-small 16 16x16
    draw icon-small 32 16x16@2x
    draw icon-small 32 32x32
    for points in 32 128 256 512; do draw icon $((points * 2)) "${points}x$points@2x"; done
    for points in 128 256 512; do draw icon $points "${points}x$points"; done
    iconutil -c icns "$work/Hyssop.iconset" -o "$resources/Hyssop.icns"
    python3 -I tools/shrink_icons.py "$resources/Hyssop.icns"
}

# The pictures that can be chosen in the settings. They are kept drawn, as sips leaves out some of the light in a few of them.
copy_icons() {
    mkdir "$resources/icons"
    cp assets/icons/*.png "$resources/icons"
}

copy_licences() {
    blood_home=$(dirname "$(realpath "$(command -v blood)")")
    mkdir -p "$resources/Licences/sanguina" "$resources/Licences/Blood"
    cp LICENSE THIRD-PARTY-NOTICES.md "$resources/Licences"
    cp vendor/sanguina/LICENSE vendor/sanguina/THIRD-PARTY-NOTICES.md "$resources/Licences/sanguina"
    cp "$blood_home/LICENSE" "$blood_home/THIRD-PARTY-NOTICES.md" "$blood_home/UNICODE-LICENSE.txt" "$resources/Licences/Blood"
}

# The time stamp of Apple, which notarisation asks for, is only given to a real identity.
sign() {
    case ${SIGN_AS:-} in
        '') codesign --force --options runtime --sign - "$app" ;;
        'Developer ID'*) codesign --force --options runtime --timestamp --sign "$SIGN_AS" "$app" ;;
        *) codesign --force --options runtime --timestamp=none ${SIGN_FROM:+--keychain "$SIGN_FROM"} --sign "$SIGN_AS" "$app" ;;
    esac
}

check() {
    codesign --verify --strict --deep "$app"
    others=$(otool -L "$program" | tail -n +2 | awk '{ print $1 }' | grep -vE '^(/System/Library/Frameworks|/usr/lib)/' || true)
    [ -z "$others" ] || fail "the program needs libraries that are not of the system: $others"
    # paths of this checkout or of the user, which would also tell who built it
    if grep -rqF -e "$PWD" -e "$HOME" "$app"; then fail "a path of this Mac is in the application"; fi
}

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$resources"
build_program
write_info
make_icon
copy_icons
copy_licences
sign
check
# the Finder and the Dock look at the icon of an application again only when it is another one to them
touch "$app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
echo "$app $version"
