#!/usr/bin/env bash
# Rebuilds Notch.app, quits any running copy, and launches the new one.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" "${1:-debug}"
pkill -x Notch 2>/dev/null || true
open "$ROOT/build/Notch.app"
