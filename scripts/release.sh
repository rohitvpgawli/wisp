#!/bin/bash
# Builds, signs with Developer ID, notarizes, and staples dist/Wisp-<version>.zip, then writes the update feed
# (dist/updates/appcast.xml) that installed copies of Wisp read. Upload both to the GitHub release v<version>.
# One-time setup: xcrun notarytool store-credentials wisp-notary --apple-id <id> --team-id <team>
#                 ./scripts/setup-updates.sh   (makes the update key and commits its public half)
#   SIGN_IDENTITY   "Developer ID Application: Name (TEAMID)"   NOTARY_PROFILE  keychain profile (default wisp-notary)
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to your Developer ID Application identity}"
case "$SIGN_IDENTITY" in "Developer ID Application"*) ;; *) echo "Release builds need a Developer ID Application identity." >&2; exit 1;; esac
VERSION="${VERSION:-0.2.0}"
# A release must map to a commit, so customer reports can be traced to the exact code.
if [ -n "$(git status --porcelain)" ]; then echo "Commit your changes before releasing." >&2; exit 1; fi
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then echo "v$VERSION is already tagged. Set a new VERSION." >&2; exit 1; fi
# Without the update key this build couldn't update itself later, and its users would be stuck on it.
if [ ! -s Resources/SparklePublicKey ]; then echo "No update key yet. Run ./scripts/setup-updates.sh once, commit Resources/SparklePublicKey, then release." >&2; exit 1; fi
export SIGN_IDENTITY VERSION
./scripts/test-core.sh
./scripts/build-app.sh
APP=dist/Wisp.app
# Notarization requires a secure timestamp.
codesign --force --options runtime --timestamp --entitlements Resources/Wisp.entitlements --sign "$SIGN_IDENTITY" "$APP"
ZIP="dist/Wisp-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "${NOTARY_PROFILE:-wisp-notary}" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl --assess --type execute --verbose "$APP"
# The update feed. generate_appcast signs the zip with the private key in your login keychain (macOS asks to allow it).
SPARKLE_BIN="$(dirname "$(find .build/artifacts -name generate_appcast -path '*/bin/*' | head -1)")"
UPDATES=dist/updates
rm -rf "$UPDATES"; mkdir -p "$UPDATES"
cp "$ZIP" "$UPDATES/"
# Optional release notes: docs/release-notes/<version>.md shows in the update window.
[ -f "docs/release-notes/$VERSION.md" ] && cp "docs/release-notes/$VERSION.md" "$UPDATES/Wisp-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" --download-url-prefix "https://github.com/rohitvpgawli/wisp/releases/download/v$VERSION/" "$UPDATES"
grep -q "sparkle:edSignature" "$UPDATES/appcast.xml" || { echo "appcast.xml has no signature. Is the update key in this Mac's keychain?" >&2; exit 1; }
git tag -a "v$VERSION" -m "Wisp $VERSION"
echo "Release ready: $ZIP and $UPDATES/appcast.xml (tagged v$VERSION)."
echo "Next: git push origin v$VERSION, then attach everything in $UPDATES and your Wisp.dmg to the GitHub release v$VERSION and publish it as the latest release."
