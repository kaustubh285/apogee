#!/usr/bin/env bash
# Builds a release Notch.app and installs it to ~/Applications, the copy that launches at login.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" release
pkill -x Notch 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Notch.app"
cp -R "$ROOT/build/Notch.app" "$HOME/Applications/Notch.app"
open "$HOME/Applications/Notch.app"
echo "Installed to ~/Applications/Notch.app"
