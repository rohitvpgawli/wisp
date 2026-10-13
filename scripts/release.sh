#!/bin/bash
# Builds, signs with Developer ID, notarizes, and staples dist/Wisp-<version>.zip.
# One-time setup: xcrun notarytool store-credentials wisp-notary --apple-id <id> --team-id <team>
#   SIGN_IDENTITY   "Developer ID Application: Name (TEAMID)"   NOTARY_PROFILE  keychain profile (default wisp-notary)
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to your Developer ID Application identity}"
: "${SUPPORT_EMAIL:?Set SUPPORT_EMAIL to the address Send Feedback writes to}"
case "$SIGN_IDENTITY" in "Developer ID Application"*) ;; *) echo "Release builds need a Developer ID Application identity." >&2; exit 1;; esac
VERSION="${VERSION:-0.2.0}"
export SIGN_IDENTITY VERSION SUPPORT_EMAIL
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
echo "Release ready: $ZIP"
