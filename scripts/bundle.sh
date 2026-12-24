#!/usr/bin/env bash
# Builds Apogee.app from the Swift package. No Xcode required (Command Line Tools is enough).
# Usage: scripts/bundle.sh [debug|release]   (default: release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Apogee.app"

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Apogee"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Apogee"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Sign with the stable local identity when it exists (scripts/make-signing-identity.sh), so Bluetooth and
# Accessibility grants survive rebuilds. Otherwise fall back to an ad-hoc signature, which changes every build.
# Hardened runtime either way, so other processes can't inject code and inherit the app's permissions.
IDENTITY="Notch Local Signing"
KEYCHAIN="$HOME/Library/Keychains/notch-signing.keychain-db"
[ -f "$KEYCHAIN" ] && security unlock-keychain -p "" "$KEYCHAIN" 2>/dev/null || true
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  codesign --force --options runtime --sign "$IDENTITY" "$APP" >/dev/null
  echo "Signed with \"$IDENTITY\""
else
  codesign --force --options runtime --sign - "$APP" >/dev/null
  echo "Ad-hoc signed (run scripts/make-signing-identity.sh for a stable signature)"
fi

echo "Built $APP"
