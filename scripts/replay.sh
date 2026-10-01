#!/bin/bash
# Replays a Diagnostics recording through Apple's recognizer. See scripts/replay.swift for options.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/replay .build/module-cache
if [ ! -x .build/replay/replay ] || [ scripts/replay.swift -nt .build/replay/replay ]; then
  swiftc -parse-as-library -module-cache-path "$PWD/.build/module-cache" scripts/replay.swift -o .build/replay/replay
fi
exec .build/replay/replay "$@"
