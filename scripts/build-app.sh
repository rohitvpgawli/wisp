#!/bin/bash
# Builds dist/Wisp.app.
#   SIGN_IDENTITY  codesigning identity (default: first "Developer ID Application", then "Apple Development",
#                  then the self-signed "Wisp Local Signing" certificate, else ad hoc)
#   SUPPORT_EMAIL  address Send Feedback writes to (default support@trillium.one)
#   VERSION        marketing version (default 0.2.0)   BUILD  build number (default: git commit count)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.2.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
mkdir -p .build/cache .build/module-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"
FLAGS=(-c release --arch arm64 --cache-path "$PWD/.build/cache" --disable-sandbox)
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/Wisp"

APP="$PWD/dist/Wisp.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Wisp"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # regenerate with scripts/make-icon.sh
cp Resources/ThirdPartyNotices.txt "$APP/Contents/Resources/"      # FluidAudio's Apache licence and the Parakeet model's CC BY 4.0 credit
# FluidAudio's resource bundle (its Bundle.module looks in Contents/Resources). Wisp's code paths don't read it; it's there so nothing can trap.
cp -R "$(dirname "$BIN")/FluidAudio_FluidAudio.bundle" "$APP/Contents/Resources/"
# Sparkle, the updater (Sources/Wisp/Updates.swift). SwiftPM puts the prebuilt framework next to the binary.
mkdir -p "$APP/Contents/Frameworks"
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
# The update key (public half) from scripts/setup-updates.sh. Without it the build carries no feed, and Wisp never checks.
UPDATE_KEYS=""
if [ -s Resources/SparklePublicKey ]; then
  UPDATE_KEYS="<key>SUFeedURL</key><string>https://quietmachines.fyi/wisp/appcast.xml</string>
<key>SUPublicEDKey</key><string>$(tr -d '[:space:]' < Resources/SparklePublicKey)</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><true/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Wisp</string>
<key>CFBundleIdentifier</key><string>studio.wisp.mac</string>
<key>CFBundleName</key><string>Wisp</string>
<key>CFBundleDisplayName</key><string>Wisp</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>LSUIElement</key><true/>
<key>WispSupportEmail</key><string>${SUPPORT_EMAIL:-support@trillium.one}</string>
<key>NSHumanReadableCopyright</key><string>© $(date +%Y) Wisp</string>
<key>NSMicrophoneUsageDescription</key><string>Wisp uses your microphone only when you start dictation. Speech is transcribed on this Mac.</string>
<key>NSAudioCaptureUsageDescription</key><string>Wisp’s notetaker transcribes the other side of your meeting on this Mac. The recording stays on this Mac unless you attach it to your note.</string>
<key>NSAppleEventsUsageDescription</key><string>Wisp saves your meeting notes to Apple Notes, and pauses Music or Spotify while you speak.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Wisp names your meeting notes after the calendar event happening now, and uses who was invited to spell names. Your calendar stays on this Mac.</string>
$UPDATE_KEYS
<key>NSSpeechRecognitionUsageDescription</key><string>Wisp turns your speech into text using Apple’s on-device speech model.</string>
</dict></plist>
PLIST

if [ -z "${SIGN_IDENTITY:-}" ]; then
  IDS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  pick() { { grep -o "\"$1[^\"]*\"" <<<"$IDS" || true; } | head -1 | tr -d '"'; }
  SIGN_IDENTITY="$(pick "Developer ID Application")"
  [ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="$(pick "Apple Development")"
  # A self-signed local certificate keeps a stable identity, so macOS remembers permissions across rebuilds.
  if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$({ security find-identity -p codesigning 2>/dev/null | grep '"Wisp Local Signing"' || true; } | head -1 | awk '{print $2}')"
  fi
  [ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"
fi
if [ "$SIGN_IDENTITY" = "-" ]; then
  echo "warning: no signing identity found; signing ad hoc. macOS will forget Microphone and Accessibility permission after every rebuild." >&2
  echo "         Set SIGN_IDENTITY or install an Apple Development certificate to keep permissions between builds." >&2
fi
# Release identities get a secure timestamp on the nested code too (notarization needs it); release.sh re-signs the app.
TIMESTAMP=--timestamp=none
case "$SIGN_IDENTITY" in "Developer ID Application"*) TIMESTAMP=--timestamp;; esac
# Hardened runtime only loads frameworks signed by the same team. Ad hoc and the self-signed local certificate have no
# team, so local builds turn library validation off; Developer ID and Apple Development builds keep it on.
ENTITLEMENTS=Resources/Wisp.entitlements
case "$SIGN_IDENTITY" in
  "Developer ID Application"*|"Apple Development"*) ;;
  *) ENTITLEMENTS="$PWD/.build/Wisp-local.entitlements"; cp Resources/Wisp.entitlements "$ENTITLEMENTS"
     plutil -insert com.apple.security.cs.disable-library-validation -bool true "$ENTITLEMENTS";;
esac
# Sign Sparkle inside out, as its docs list it (sparkle-project.org/documentation/sandboxing, Code Signing).
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for part in "$SPARKLE/XPCServices/Installer.xpc" "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app"; do
  [ -e "$part" ] && codesign --force --options runtime $TIMESTAMP --sign "$SIGN_IDENTITY" "$part"
done
[ -e "$SPARKLE/XPCServices/Downloader.xpc" ] && codesign --force --options runtime $TIMESTAMP --preserve-metadata=entitlements --sign "$SIGN_IDENTITY" "$SPARKLE/XPCServices/Downloader.xpc"
codesign --force --options runtime $TIMESTAMP --sign "$SIGN_IDENTITY" "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --options runtime --timestamp=none --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
echo "Built $APP ($VERSION build $BUILD, signed: $SIGN_IDENTITY, updates: $([ -n "$UPDATE_KEYS" ] && echo on || echo off))"
