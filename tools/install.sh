#!/bin/sh
# Builds the application and puts a copy of it into /Applications, where Spotlight finds it: tools/install.sh
# With --built it takes build/Hyssop.app as it is.
set -eu
cd "$(dirname "$0")/.."

installed=/Applications/Hyssop.app
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# an open window would start the engines of a new version for its next documents
if pgrep -f "^$installed/Contents/MacOS/hyssop" >/dev/null; then
    echo "install.sh: Hyssop is open: quit it first" >&2
    exit 1
fi
[ "${1:-}" = --built ] || tools/package.sh
rm -rf "$installed.new"
ditto build/Hyssop.app "$installed.new"
codesign --verify --strict --deep "$installed.new"
rm -rf "$installed"
mv "$installed.new" "$installed"
# PDFs are opened with the installed one, and not with the one in build
"$register" -u "$PWD/build/Hyssop.app" || true
"$register" -f "$installed"
echo "$installed"
