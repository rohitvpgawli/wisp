#!/bin/bash
# Transcribes Diagnostics recordings with Parakeet for scripts/eval.py --engine. See tools/parakeet-eval/Sources/parakeet-eval/main.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
tool=tools/parakeet-eval
if [ ! -x $tool/.build/release/parakeet-eval ] || [ $tool/Sources/parakeet-eval/main.swift -nt $tool/.build/release/parakeet-eval ]; then
  echo "Building the Parakeet eval tool (the first build takes a few minutes)…"
  swift build --package-path $tool -c release --arch arm64 --disable-sandbox --cache-path "$PWD/.build/cache" 2>&1 | grep -E "error|warning: unable|Build complete" || true
fi
exec $tool/.build/release/parakeet-eval --out .build/parakeet-eval "$@"
