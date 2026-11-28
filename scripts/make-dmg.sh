#!/bin/zsh
# Makes build/Behind-the-Wheel-<version>.dmg from "build/Behind the Wheel.app".
# The disk image holds the app and a shortcut to Applications, so people can drag one onto the other.
# Run ./scripts/build-app.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/Behind the Wheel.app"
[[ -d "$APP" ]] || { echo "Build the app first: ./scripts/build-app.sh" >&2; exit 1; }
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Behind-the-Wheel-$VERSION.dmg"
STAGE="build/dmg-stage"

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Behind the Wheel.app"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Behind the Wheel" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --sign - "$DMG"
hdiutil verify "$DMG" >/dev/null
echo "Made $DMG ($(du -h "$DMG" | cut -f1))"
