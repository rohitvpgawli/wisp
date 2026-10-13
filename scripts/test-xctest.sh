#!/bin/bash
# Builds and runs Tests/WispCoreTests without Xcode, against the stand-in XCTest in scripts/xctest-shim.
# Test methods are found by name (func test…) and called from a generated runner.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/.build/xctest-shim"
rm -rf "$OUT" && mkdir -p "$OUT/WispCore"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
swiftc -parse-as-library -emit-module -emit-library -static -module-name XCTest -o "$OUT/libXCTest.a" -emit-module-path "$OUT/XCTest.swiftmodule" scripts/xctest-shim/XCTest.swift
swiftc -parse-as-library -emit-module -emit-library -static -enable-testing -module-name WispCore -o "$OUT/libWispCore.a" -emit-module-path "$OUT/WispCore.swiftmodule" Sources/WispCore/*.swift
{
  echo "import XCTest"
  echo "@main struct Runner { static func main() {"
  echo "  var ran = 0"
  # Each test method belongs to the XCTestCase subclass declared most recently above it.
  awk 'match($0, /class [A-Za-z0-9_]+: XCTestCase/) { split(substr($0, RSTART, RLENGTH), c, /[ :]/); cls = c[2] }
       match($0, /func test[A-Za-z0-9_]*/) { print "  " cls "()." substr($0, RSTART + 5, RLENGTH - 5) "(); ran += 1" }' Tests/WispCoreTests/*.swift
  echo '  print(failures == 0 ? "All \(ran) XCTest methods passed." : "\(failures) assertion(s) failed in \(ran) methods."); exit(failures == 0 ? 0 : 1)'
  echo "} }"
} > "$OUT/Runner.swift"
swiftc -parse-as-library -I "$OUT" -L "$OUT" -lXCTest -lWispCore -o "$OUT/tests" Tests/WispCoreTests/*.swift "$OUT/Runner.swift"
"$OUT/tests"
