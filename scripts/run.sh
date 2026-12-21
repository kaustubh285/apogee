#!/usr/bin/env bash
# Rebuilds Apogee.app, quits any running copy, and launches the new one.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" "${1:-debug}"
pkill -x Apogee 2>/dev/null || true
open "$ROOT/build/Apogee.app"
