#!/bin/zsh
# Builds the app, copies it to ~/Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
DEST="$HOME/Applications/Behind the Wheel.app"
mkdir -p "$HOME/Applications"
pkill -x BehindTheWheel 2>/dev/null && sleep 1 || true
rm -rf "$DEST"
cp -R "build/Behind the Wheel.app" "$DEST"
open "$DEST"
echo "Installed and started: $DEST"
echo "Turn on “Start at login” in its Settings to run it at every login."
