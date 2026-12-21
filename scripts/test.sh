#!/usr/bin/env bash
# Runs the unit tests. Command Line Tools ships Swift Testing but not on SwiftPM's default
# search paths, so point at it explicitly. (With full Xcode, plain `swift test` works.)
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd)"
DEV="$(xcode-select -p)/Library/Developer"
if [ -d "$DEV/Frameworks/Testing.framework" ] && [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  exec swift test \
    -Xswiftc -F -Xswiftc "$DEV/Frameworks" \
    -Xlinker -F -Xlinker "$DEV/Frameworks" \
    -Xlinker -rpath -Xlinker "$DEV/Frameworks" \
    -Xlinker -rpath -Xlinker "$DEV/usr/lib" "$@"
fi
exec swift test "$@"
