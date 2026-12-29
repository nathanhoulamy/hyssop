#!/bin/sh
# Puts build/Hyssop.app, as tools/package.sh makes it, into build/Hyssop-VERSION.dmg, with a link to Applications beside it, and
# its checksum in a file of its own, and build/hyssop.rb, the cask for Homebrew with the version and that checksum: tools/disk_image.sh
# Nothing is shown. The image is another one each time, so what is published is the one that its cask was made with.
set -eu
cd "$(dirname "$0")/.."

app=build/Hyssop.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
image=build/Hyssop-$version.dmg
work=$(mktemp -d)
mounted=$work/mounted
trap '[ ! -d "$mounted/Hyssop.app" ] || hdiutil detach -quiet "$mounted" || hdiutil detach -quiet -force "$mounted"; rm -rf "$work"' EXIT

mkdir "$work/image" "$mounted"
# without what this Mac has noted about the files
ditto --norsrc --noextattr --noacl "$app" "$work/image/Hyssop.app"
ln -s /Applications "$work/image/Applications"
hdiutil create -quiet -ov -volname Hyssop -fs HFS+ -format ULMO -srcfolder "$work/image" "$image"

hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mounted" "$image"
codesign --verify --strict --deep "$mounted/Hyssop.app"
diff -r "$app" "$mounted/Hyssop.app"
[ "$(readlink "$mounted/Applications")" = /Applications ]
hdiutil detach -quiet "$mounted"

# with the name alone, so that `shasum -c` finds the image wherever both were downloaded to
(cd build && shasum -a 256 "${image#build/}" >"${image#build/}.sha256")
sum=$(cut -d ' ' -f 1 "$image.sha256")
sed -e "s/VERSION/$version/" -e "s/SHA256/$sum/" packaging/hyssop.rb >build/hyssop.rb
echo "$image $(stat -f %z "$image") bytes"
echo "sha256 $sum"
