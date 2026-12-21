#!/usr/bin/env bash
# Builds a release Apogee.app and installs it to ~/Applications, the copy that launches at login.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" release
pkill -x Apogee 2>/dev/null || true
rm -rf "$HOME/Applications/Notch.app"   # the old name
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Apogee.app"
cp -R "$ROOT/build/Apogee.app" "$HOME/Applications/Apogee.app"
open "$HOME/Applications/Apogee.app"
echo "Installed to ~/Applications/Apogee.app"
