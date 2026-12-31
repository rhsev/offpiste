#!/bin/sh
# Builds build/farscroll.app and installs it to /Applications.
# `--no-install` only builds.
set -e
cd "$(dirname "$0")/.."

APP=build/farscroll.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
MIN=$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)
swiftc -O -target "$(uname -m)-apple-macosx$MIN" Sources/*.swift -o "$APP/Contents/MacOS/farscroll"
cp scripts/Info.plist "$APP/Contents/Info.plist"
# A stable identity keeps the Accessibility permission across rebuilds.
IDENTITY="${CODESIGN_IDENTITY:-rhsev dev}"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
    echo "ad-hoc signature, the Accessibility permission will not survive rebuilds"
fi
echo "built $APP"
[ "$1" = "--no-install" ] && exit 0

killall farscroll 2>/dev/null || true
for i in $(seq 1 20); do
    pgrep -x farscroll >/dev/null 2>&1 || break
    sleep 0.2
done
rm -rf /Applications/farscroll.app
cp -R "$APP" /Applications/
open /Applications/farscroll.app
echo "installed /Applications/farscroll.app"
