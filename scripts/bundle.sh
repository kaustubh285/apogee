#!/usr/bin/env bash
# Builds Notch.app from the Swift package. No Xcode required (Command Line Tools is enough).
# Usage: scripts/bundle.sh [debug|release]   (default: release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Notch.app"

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Notch"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Notch"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Ad-hoc signature with the hardened runtime, so other processes can't inject code
# (DYLD_INSERT_LIBRARIES) and inherit the app's permissions. Swap for a Developer ID later if needed.
codesign --force --options runtime --sign - "$APP" >/dev/null

echo "Built $APP"
