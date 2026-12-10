# Shipping a Wisp update

Wisp updates itself with [Sparkle 2](https://sparkle-project.org). Installed copies check
`https://quietmachines.fyi/wisp/appcast.xml` once a day. That address forwards to `appcast.xml` on the newest GitHub
release, so publishing a GitHub release is what ships an update. A new version downloads in the background and
installs the next time Wisp quits. People can turn that off in Settings, or use *Check for Updates…* in the menu.

Every update is checked twice before it installs: Apple's Developer ID signature, and an EdDSA signature made with
the update key. Only the Mac that holds the private key can sign updates, so a stolen download link can't push code.

## Once, before the first release with updates

1. `./scripts/setup-updates.sh`. It makes the update key, keeps the private half in your login keychain and writes
   the public half to `Resources/SparklePublicKey`.
2. Commit `Resources/SparklePublicKey` and push.
3. Back up the private key offline. The script prints the command. If you lose it, copies already installed can't
   verify new updates until you rotate keys.

## Every release

1. Bump the version: `VERSION=0.3.0` (the build number counts commits, so it always goes up).
2. Optional: write `docs/release-notes/0.3.0.md`. It shows in the update window.
3. `SIGN_IDENTITY="Developer ID Application: …" VERSION=0.3.0 ./scripts/release.sh`. It builds, notarizes, staples,
   tags `v0.3.0` and writes `dist/updates/` (the zip, the notes and a signed `appcast.xml`). macOS asks once to let
   it use the update key: choose *Always Allow*.
4. `git push origin v0.3.0`.
5. Make the GitHub release `v0.3.0`. Attach everything in `dist/updates/` plus `dist/Wisp.dmg` and
   `dist/Wisp-0.3.0.dmg` (release.sh signs, notarizes and staples the DMG; the website's download button points to
   `releases/latest/download/Wisp.dmg`). Publish it as the latest release:
   `gh release create v0.3.0 dist/updates/* dist/Wisp.dmg dist/Wisp-0.3.0.dmg --title "Wisp 0.3.0" --notes-file docs/release-notes/0.3.0.md`

6. Upload the DMG to the Quiet Machines downloads bucket (Cloudflare R2), where every app keeps its newest DMG at
   `<app>/latest.dmg`:
   `npx wrangler r2 object put quiet-machines-downloads/wisp/latest.dmg --file dist/Wisp.dmg --content-type application/x-apple-diskimage --content-disposition 'attachment; filename="Wisp.dmg"' --remote`

Within a day every copy with updates on has found it.

## Copies on 0.2.0

0.2.0 shipped without an updater, so those copies can't find updates. People on 0.2.0 need to download once from
quietmachines.fyi/wisp. After that, updates arrive on their own.
