#!/bin/sh
# Builds build/offpiste.app and installs it to /Applications.
# `--no-install` only builds.
set -e
cd "$(dirname "$0")/.."

APP=build/offpiste.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icons/offpiste.icns "$APP/Contents/Resources/"
MIN=$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)
swiftc -O -target "$(uname -m)-apple-macosx$MIN" Sources/*.swift -o "$APP/Contents/MacOS/offpiste"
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

killall offpiste 2>/dev/null || true
for i in $(seq 1 20); do
    pgrep -x offpiste >/dev/null 2>&1 || break
    sleep 0.2
done
rm -rf /Applications/offpiste.app
cp -R "$APP" /Applications/
open /Applications/offpiste.app
echo "installed /Applications/offpiste.app"
