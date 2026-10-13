#!/bin/bash
# Regenerates Resources/AppIcon.icns and Resources/AppIcon.png from the drawing in Sources/Wisp/Brand.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
swiftc -O -parse-as-library -module-cache-path "$PWD/.build/module-cache" Sources/Wisp/Brand.swift scripts/make-icon.swift -o "$WORK/make-icon"
"$WORK/make-icon" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$WORK/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon.png
echo "Wrote Resources/AppIcon.icns and Resources/AppIcon.png"
