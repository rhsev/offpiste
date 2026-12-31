#!/bin/bash
# Builds the release archive for Apple Silicon: signed with Developer ID, notarized,
# ticket stapled. Publishes and installs nothing. For local builds use mkapp.sh.
#
#   scripts/release.sh          needs a clean tree with HEAD tagged v<version>
#   scripts/release.sh --test   skips that check, writes offpiste-v<version>-test.zip
#
# The version comes from scripts/Info.plist, the archive goes to build/. Environment:
#   SIGN_IDENTITY    default "Developer ID Application"
#   NOTARY_PROFILE   keychain profile for notarytool, default "rhsev"
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
PROFILE="${NOTARY_PROFILE:-rhsev}"
VERSION=$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)
MIN=$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)

fail() { echo "release: $*" >&2; exit 1; }

SUFFIX=""
case "${1:-}" in
    --test) SUFFIX="-test" ;;
    "")
        [ -z "$(git status --porcelain)" ] || fail "working tree is not clean"
        git tag --points-at HEAD | grep -qx "v$VERSION" || fail "HEAD is not tagged v$VERSION"
        ;;
    *) fail "usage: release.sh [--test]" ;;
esac

ZIP="$PWD/build/offpiste-v$VERSION$SUFFIX.zip"

# A separate copy keeps build/offpiste.app with the signature mkapp.sh uses.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/offpiste.app"

echo "→ building $VERSION"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build
swiftc -O -target "arm64-apple-macosx$MIN" Sources/*.swift -o "$APP/Contents/MacOS/offpiste"
cp scripts/Info.plist "$APP/Contents/Info.plist"
cp icons/offpiste.icns "$APP/Contents/Resources/"
xattr -cr "$APP"

echo "→ signing"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

echo "→ notarizing"
ditto -c -k --keepParent "$APP" "$WORK/submit.zip"
xcrun notarytool submit "$WORK/submit.zip" --keychain-profile "$PROFILE" \
    --wait --output-format json > "$WORK/notary.json" \
    || { cat "$WORK/notary.json" >&2; fail "notarization failed"; }
STATUS=$(plutil -extract status raw "$WORK/notary.json")
ID=$(plutil -extract id raw "$WORK/notary.json")
if [ "$STATUS" != "Accepted" ]; then
    xcrun notarytool log "$ID" --keychain-profile "$PROFILE" >&2 || true
    fail "notarization ended with $STATUS"
fi
xcrun stapler staple -q "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

# Check what is in the archive, not what was put into it.
echo "→ checking the archive"
mkdir "$WORK/check"
ditto -x -k "$ZIP" "$WORK/check"
OUT="$WORK/check/offpiste.app"
[ "$(plutil -extract CFBundleShortVersionString raw "$OUT/Contents/Info.plist")" = "$VERSION" ] \
    || fail "archive has the wrong version"
[ "$(lipo -archs "$OUT/Contents/MacOS/offpiste")" = "arm64" ] || fail "archive is not arm64"
codesign --verify --deep --strict "$OUT"
xcrun stapler validate -q "$OUT"
spctl --assess --type execute "$OUT"

echo "→ $ZIP"
echo "  notarization $ID"
echo "  sha256 $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
