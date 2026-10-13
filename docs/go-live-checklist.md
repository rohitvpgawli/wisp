# Wisp go-live and sellability checklist

Expands the go-live gate in [CLAUDE.md](../CLAUDE.md). Status reflects the repo as of 2026-10-09:
**Done** = in place and verified, **Partial** = exists but unproven or incomplete, **Missing** = not started.

## 1. Dictation quality (the gate: no lost words)

| Item | Status | Evidence / next step |
|---|---|---|
| Recognition accuracy | Partial | [evals/report.md](../evals/report.md): 83% recognition, 82% output, 1 of 22 exact matches. Re-run with more sessions and track exact-match rate. |
| No lost words | Partial | Verify with Diagnostics recordings via `scripts/eval.py`. Target: zero dropped sentences across a full eval set. |
| Time to text after a pause | Partial | Median 2.2s in the eval (mostly the pause setting). Decide a target and measure it on a fresh eval. |
| Numbers and times | Partial | Eval shows "fifth floor" → "5th floor" and "1030" → "10:30" misses. Check whether `Formatting` should spell out ordinals. |
| Languages | Partial | Picker now shown in Settings (`MainView.showsLanguages`). Only English is evaluated. Add a script per language before claiming support. |
| Mixed Indian languages + English | Partial | `mul-IN` lane exists. Untested in evals. |
| Speech in an unselected language | Done | Low-confidence hint (`Model.lowConfidence`) suggests adding a language, once per session. |
| Filler, stutter and self-correction cleanup | Done | Rules in `Formatting`/`TextProcessor`; AI pass is opt-in and experimental. |

## 2. Insertion (the gate: verified across common apps)

| Item | Status | Evidence / next step |
|---|---|---|
| Paste into native apps | Partial | Not tested as a matrix. Run the list: Notes, Chrome, Gmail, Google Docs, Slack, Discord, VS Code, Terminal. Record pass/fail per app. |
| Electron and Chromium apps | Partial | `AXManualAccessibility` is set. Verify in Slack and VS Code. |
| Secure fields refused | Done | `Insertion.verify` refuses secure fields. |
| Clipboard restored | Done | Restored after 1.5 s; `pendingRestore` keeps the original across back-to-back pastes. Test with an image on the clipboard. |
| Insertion after switching apps mid-sentence | Done | `verify` refuses a provably different field. |
| Copy-only fallback when paste is blocked | Partial | Copy-only mode exists; no automatic fallback when Accessibility is missing. Consider one. |

## 3. First run and permissions (the gate: guided first-run permissions)

| Item | Status | Evidence / next step |
|---|---|---|
| Microphone permission prompt | Done | Welcome guide asks; after a refusal it opens the Microphone pane. |
| Accessibility guidance | Partial | Welcome guide step with a live check (polled every second); Wisp comes back to the front once granted. Needs a run on a clean Mac/user account. |
| Stale Accessibility grant after rebuild or update | Partial | "Reset it and ask again" in the guide and *Reset* in Settings run `tccutil reset Accessibility studio.wisp.mac`. Confirm it works without admin on a clean account. |
| Speech model download | Partial | Guide's language step shows install status and download progress (`SpeechAssets`). Offline failure shows the error with *Try again*; untested offline. |
| Onboarding that ends with a successful test dictation | Partial | Last guide step: dictate into a field in Wisp's window; turns green when text lands. Verify end to end in a signed build. |

## 3b. Meeting notes

| Item | Status | Evidence / next step |
|---|---|---|
| Bottom launcher | Partial | `Capsule.swift`; states checked with `-WispSnapshotCapsule`. Verify hover and clicks on a real screen, with the Dock shown and hidden, and on a second display. |
| Both sides captured | Partial | Microphone plus a Core Audio process tap. Verify on Zoom, Meet in Chrome, and FaceTime, including denying System Audio Recording. |
| Notes quality | Partial | `-WispNotesEval` shows good summaries; the small model sometimes drops an action item. Tune on real meeting transcripts. |
| Saved to Apple Notes | Partial | First auto-save worked on 2026-10-11. Now review-first with recordings attached; verify attachments land (Notes is sandboxed), the Automation prompt, a refusal, and iCloud vs On My Mac. |
| Notes widget | Partial | States checked with `-WispSnapshotCapsule`. Verify typing in the panel while a meeting app is frontmost, draft restore after quit, and Discard. |
| Import a recording | Partial | `-WispImportEval` on 2026-10-11: a 39 s voice memo (.m4a) and the same as a video (.mp4) in ~3 s, a real 140 s dictation recording in 4 s, a 7 min 75 MB .wav in 9 s with a 1.6 MB compact copy attached; silence, a corrupt file and a .txt fail with plain messages. Widget and launcher states in `-WispSnapshotCapsule`. Verify a real Voice Memos file and a 60-minute Zoom recording, the open panel and drag and drop in the running app, and the attachment in Notes. |
| Long meetings | Partial | Condensing tested at ~1,500 words. Verify a real 60-minute call for memory, transcription drift, and time to write. |

## 4. Distribution

| Item | Status | Evidence / next step |
|---|---|---|
| Developer ID signing | Partial | [scripts/release.sh](../scripts/release.sh) requires a Developer ID identity. Needs a real run with your certificate. |
| Notarization and stapling | Partial | Script covers it. Needs a `wisp-notary` profile and a successful run. |
| Installer format | Missing | Ships as a zip. Decide between zip and DMG. |
| Auto-update | Missing | No update code. Sparkle with EdDSA-signed appcasts is the standard choice. |
| Minimum OS and Mac type | Decision | Requires macOS 26 and Apple silicon. BetterWispr supports macOS 14+ and Intel. Decide whether to add a fallback recognizer for older systems. |
| Release notes and changelog | Missing | Needed for the auto-update feed. |
| Uninstall guide | Missing | Document where Wisp keeps data (`~/Library/Application Support/Wisp`) and how to remove permissions. |

## 5. Commerce

| Item | Status | Evidence / next step |
|---|---|---|
| Pricing model | Decision | BetterWispr is free and open source. Choose the model before building licensing. |
| License keys and activation | Missing | Needs network calls. See section 6. |
| Checkout and payments | Missing | Pick a merchant of record (e.g. Paddle, Lemon Squeezy, Gumroad). |
| Trial | Missing | Decide whether it is time-limited or feature-limited. |
| Refund policy | Missing | Write it before launch. |
| Terms of service and EULA | Missing | Needed at checkout. |
| Privacy policy | Missing | BetterWispr publishes one at `/privacy`. Wisp needs one that matches section 6. |
| Support contact | Missing | A support email and a page for bug reports. |
| Landing page and download page | Missing | Lead with live insertion and "nothing leaves your Mac". |

## 6. Privacy claims and telemetry (keep claims true)

| Item | Status | Evidence / next step |
|---|---|---|
| "No network code" | Done today | `grep` finds no networking in `Sources/`. This claim becomes false once updates or licensing are added. |
| Update checks | Missing | Reword the claim to "no audio or text leaves your Mac; the app only checks for updates and licenses". |
| Opt-in crash reports | Missing | Opt-in only, with a list of what is sent, shown before enabling. |
| Analytics on the Analytics tab | Done | Stays local in `state.json`. Numbers only, no text. |
| Diagnostics recordings | Done | Off by default. Say clearly that recordings include audio. |

Once the product makes any network request, update the README "Privacy" section and the landing page to match. Do not claim "no network" for a build that does not have it.

## 7. Engineering checks before each release

- [ ] `./scripts/test-core.sh` passes (run here).
- [ ] `swift test` passes in Xcode. XCTest is unavailable on the dev Mac, so run this on a machine with Xcode.
- [ ] `-WispSnapshot` renders every notch state with no layout regressions (light and dark).
- [ ] `-WispSnapshotPages` and `-WispSnapshotAnalytics` render the Dictionary, Settings, and Analytics tabs.
- [ ] Insertion matrix (section 2) re-run.
- [ ] Eval re-run on the same script set, with the result compared to the last report.
- [ ] Release build notarized, stapled, and `spctl --assess` passes.
- [ ] Upgrade from the previous version keeps permissions and `state.json` intact.

## 8. Product gaps versus BetterWispr

These are competitive gaps, not blockers. Decide which to build before launch.

| Feature | Status | Notes |
|---|---|---|
| Languages in Settings | Done | Now shown. Needs evals per language (section 1). |
| Cleanup levels (None / Light / Medium) | Missing | Wisp has rules-only cleanup and an opt-in AI pass. A "None" level is cheap and builds trust. |
| Per-app writing style | Missing | Map bundle IDs to casual or formal. |
| Learn from corrections | Missing | Prompt after a manual fix; reuse `Vocabulary.correct`. |
| Custom shortcut with F-keys | Partial | `Shortcut` validation exists. Confirm F-keys are accepted. |
| Hold-to-talk and toggle | Done | Both supported. |
| Notetaker (meetings) | Deferred | Large separate product. |
| Side utility (coding agents, sticky notes) | Deferred | See [docs/side-utility-prd.md](side-utility-prd.md). Shelve until dictation sells. |

## 9. Decisions needed from you

1. Pricing model (one-time, subscription, or open core).
2. Whether to support macOS 14/15 and Intel with a fallback recognizer, or keep macOS 26 and Apple silicon.
3. Whether to add a third-party engine (Whisper or Parakeet) for more languages. CLAUDE.md currently defers this.
4. Merchant of record and installer format.
