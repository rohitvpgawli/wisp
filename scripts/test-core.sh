#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/core-tests .build/module-cache
cp scripts/test-core.swift .build/core-tests/main.swift
swiftc -module-cache-path "$PWD/.build/module-cache" Sources/WispCore/*.swift .build/core-tests/main.swift -o .build/core-tests/checks
.build/core-tests/checks
