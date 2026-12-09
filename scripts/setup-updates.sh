#!/bin/bash
# One time, on the Mac you release from: makes Wisp's update key with Sparkle's generate_keys.
# The private half stays in your login keychain (never in this repo). The public half goes in Resources/SparklePublicKey,
# which build-app.sh embeds, so every installed copy can tell a real update from a fake one.
# Back up the private key somewhere safe:  <sparkle bin>/generate_keys -x ~/wisp-update-key.txt  (then store it offline).
# Lose it and the copies already out there can't verify new updates until you rotate keys.
set -euo pipefail
cd "$(dirname "$0")/.."
swift package resolve >/dev/null
TOOL="$(find .build/artifacts -name generate_keys -path '*/bin/*' | head -1)"
[ -n "$TOOL" ] || { echo "Couldn't find Sparkle's generate_keys under .build/artifacts. Run swift build once, then retry." >&2; exit 1; }
# Creates the key if there isn't one and reuses it if there is; either way it prints <string>PUBLIC_KEY</string>.
KEY="$("$TOOL" | sed -n 's:.*<string>\(.*\)</string>.*:\1:p' | head -1)"
[ -n "$KEY" ] || { echo "generate_keys didn't print a public key." >&2; exit 1; }
printf '%s\n' "$KEY" > Resources/SparklePublicKey
echo "Public update key saved to Resources/SparklePublicKey: $(cat Resources/SparklePublicKey)"
echo "Commit it: git add Resources/SparklePublicKey && git commit -m 'Add the update key'"
