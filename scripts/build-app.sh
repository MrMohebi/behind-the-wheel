#!/bin/zsh
# Builds "build/Behind the Wheel.app" with the Command Line Tools (no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
APP="build/Behind the Wheel.app"
REF="${GITHUB_REF_NAME:-}"; VERSION="${REF#v}"; [[ "$VERSION" =~ ^[0-9] ]] || VERSION=0.1.0

./scripts/fetch-model.sh

echo "Checking the core logic…"
swift run -c release wheel-checks

echo "Building the app…"
swift build -c release --product BehindTheWheel
BIN="$(swift build -c release --show-bin-path)/BehindTheWheel"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BehindTheWheel"

# Compile the model once here, so the app doesn't have to at launch.
mkdir -p build/tools
if [[ ! -x build/tools/compile-model || scripts/compile-model.swift -nt build/tools/compile-model ]]; then
  swiftc -O scripts/compile-model.swift -o build/tools/compile-model
fi
build/tools/compile-model Models/FaceEmbedding.mlmodel "$APP/Contents/Resources/FaceEmbedding.mlmodelc"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Behind the Wheel</string>
  <key>CFBundleDisplayName</key><string>Behind the Wheel</string>
  <key>CFBundleIdentifier</key><string>io.github.mrmohebi.behindthewheel</string>
  <key>CFBundleExecutable</key><string>BehindTheWheel</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key>
  <string>Behind the Wheel checks the camera for your face and locks the Mac when you've been away. Pictures stay on this Mac and are never saved or sent.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature. macOS may ask for camera permission again after each rebuild.
codesign --force --deep --sign - "$APP"
echo "Built $ROOT/$APP"
