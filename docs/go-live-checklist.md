# Wisp go-live and sellability checklist

Expands the go-live gate in [CLAUDE.md](../CLAUDE.md). Status reflects the repo as of 2026-10-13 (branch `go-live`). Wisp launches as one product at **$9 one-time**: dictation and meeting notes together, no beta label.
**Done** = in place and verified, **Partial** = exists but unproven or incomplete, **Missing** = not started.

## 1. Dictation quality (the gate: no lost words)

| Item | Status | Evidence / next step |
|---|---|---|
| Recognition accuracy | Partial | [evals/report.md](../evals/report.md): 83% recognition, 82% output, 1 of 22 exact matches. Re-run with more sessions and track exact-match rate. |
| No lost words | Partial | Verify with Diagnostics recordings via `scripts/eval.py`. Target: zero dropped sentences across a full eval set. |
| Time to text after a pause | Partial | Default pause lowered 2.0 → 1.5 s. `scripts/pause-gaps.py` on 20 Diagnostics sessions: 1.5 s cuts 5.9% of mid-sentence pauses (2.0 s: 3.5%; 1.2 s gains nothing more). Re-run on spontaneous speech, not only read scripts. |
| Numbers and times | Done | "1030 AM" → "10:30 AM"; ordinals under ten now read as words ("5th floor" → "fifth floor"), dates keep digits ("Oct 5th"). |
| Languages | Partial | Picker now shown in Settings (`MainView.showsLanguages`). Only English is evaluated. Add a script per language before claiming support. |
| Mixed Indian languages + English | Partial | `mul-IN` lane exists. Untested in evals. |
| Speech in an unselected language | Done | Low-confidence hint (`Model.lowConfidence`) suggests adding a language, once per session. |
| Filler, stutter and self-correction cleanup | Done | Cleanup levels None / Standard / Smart. None keeps the recognizer's exact words (only your dictionary, snippets and spoken commands); Smart adds the on-device AI pass. |

## 2. Insertion (the gate: verified across common apps)

| Item | Status | Evidence / next step |
|---|---|---|
| Paste into native apps | Partial | Not tested as a matrix. Run the list: Notes, Chrome, Gmail, Google Docs, Slack, Discord, VS Code, Terminal. Record pass/fail per app. |
| Electron and Chromium apps | Partial | `AXManualAccessibility` is set. Verify in Slack and VS Code. |
| Secure fields refused | Done | `Insertion.verify` refuses secure fields. |
| Clipboard restored | Done | Restored after 1.5 s; `pendingRestore` keeps the original across back-to-back pastes. Test with an image on the clipboard. |
| Insertion after switching apps mid-sentence | Done | `verify` refuses a provably different field. |
| Never a false "Inserted" | Done | Each paste is confirmed by the focused field's length and selection (`Insertion.landed`). Not taken, Accessibility off, or no text field in focus (Finder): the sentence is kept and the session ends in the notch with *Copy text*. `-WispPasteTest` on 2026-10-13: 10 of 10 verdicts correct (table below). Only ChatGPT's app can't be checked; it counts as landed, which was true in every run. |
| Secure Keyboard Entry | Done | Tested: it doesn't block Wisp's paste (Terminal with it on took the text), and Terminal holds secure input only while frontmost. No special handling needed. |
| Copy fallback when paste is blocked | Done | Automatic: see the row above. Copy-only mode remains as a setting. |

### Paste check results (`-WispPasteTest`, 2026-10-13)

| App | Field reported | Paste check said | Truth |
|---|---|---|---|
| TextEdit | AXTextArea | landed | landed |
| TextEdit, same-length replacement of a selection | AXTextArea | landed (via the cursor move) | landed |
| Safari textarea | AXTextArea | landed | landed |
| Safari contenteditable | AXTextArea | landed | landed |
| Cursor editor | AXTextArea | landed | landed |
| Claude (focus on a menu button) | AXPopUpButton | didn't land → Copy | didn't land |
| ChatGPT | none | can't tell → counted as landed | landed |
| Terminal | AXTextArea | landed | landed |
| Terminal with Secure Keyboard Entry | AXTextArea | landed | landed |
| TextEdit while Terminal has Secure Keyboard Entry | AXTextArea | landed | landed |

Still to do by hand with real dictation: Claude and ChatGPT with the prompt focused, Slack, Chrome (Gmail, Google Docs), Notes, iTerm2.

### Insertion matrix (fill in on a signed build)

For each app: dictate two sentences hands-free into the main text field. Pass = both land once, in order, with a space between, and no "didn't land" message. Also try once with nothing focused (expect the Copy view).

| App | Field | Lands | No false "didn't land" | Notes |
|---|---|---|---|---|
| Cursor | Agent prompt | | | |
| VS Code | Editor, and Copilot chat | | | |
| Claude (desktop) | Prompt | | | |
| ChatGPT (desktop) | Prompt | | | |
| Chrome | Gmail compose, Google Docs | | | |
| Safari | A web form | | | |
| Slack | Message box | | | |
| Notes | Note body | | | |
| Terminal | Shell prompt (with and without Secure Keyboard Entry) | | | |
| iTerm2 | Shell prompt | | | |
| Messages | Message box | | | |
| Finder | Rename a file | | | |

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
| Launch status | Decided | Ships with dictation as one product, not labeled beta. The rows below are still to verify on real calls before launch. |
| Both sides captured | Partial | Microphone plus a Core Audio process tap. Verify on Zoom, Meet in Chrome, and FaceTime, including denying System Audio Recording. |
| Notes quality | Partial | `-WispNotesEval` shows good summaries; the small model sometimes drops an action item. Tune on real meeting transcripts. |
| Saved to Apple Notes | Partial | First auto-save worked on 2026-10-11. Now review-first with recordings attached; verify attachments land (Notes is sandboxed), the Automation prompt, a refusal, and iCloud vs On My Mac. |
| Notes widget | Partial | States checked with `-WispSnapshotCapsule`. Verify typing in the panel while a meeting app is frontmost, draft restore after quit, and Discard. |
| Import a recording | Partial | `-WispImportEval` on 2026-10-11: a 39 s voice memo (.m4a) and the same as a video (.mp4) in ~3 s, a real 140 s dictation recording in 4 s, a 7 min 75 MB .wav in 9 s with a 1.6 MB compact copy attached; silence, a corrupt file and a .txt fail with plain messages. Widget and launcher states in `-WispSnapshotCapsule`. Verify a real Voice Memos file and a 60-minute Zoom recording, the open panel and drag and drop in the running app, and the attachment in Notes. |
| Long meetings | Partial | Condensing tested at ~1,500 words. Verify a real 60-minute call for memory, transcription drift, and time to write. |

## 4. Distribution

**Held** (2026-10-13): installer and update testing aren't done yet. Agreed plan when it resumes: a DMG with a drag-to-Applications layout (a zip run from Downloads gets App Translocation, which breaks the Accessibility grant); Sparkle 2 with EdDSA-signed appcasts, embedded by `build-app.sh`; confirm an update keeps the Accessibility grant (same Developer ID, same designated requirement).

| Item | Status | Evidence / next step |
|---|---|---|
| Developer ID signing | Done | 0.3.0 (2026-12-09) signed with Developer ID Application: One Trinity Consulting Inc., Sparkle signed inside out by `build-app.sh`. |
| Notarization and stapling | Done | 0.3.0: app and DMG both accepted by notarytool and stapled by `release.sh`; the published DMG and update zip pass `spctl` as "Notarized Developer ID". |
| Installer format | Done | Signed, notarized DMG (Wisp.app + Applications link) made by `release.sh`; `releases/latest/download/Wisp.dmg` serves it. |
| Auto-update | Partial | Sparkle 2.10.1 live from 0.3.0: feed `quietmachines.fyi/wisp/appcast.xml` → the GitHub release, EdDSA-signed (verified after download). Still to prove: the first real update (0.3.0 → next) installs and keeps the Accessibility grant. 0.2.0 has no updater, so its users download 0.3.0 once. Private key backup: export with `generate_keys -x`, keep it offline. |
| Minimum OS and Mac type | Decision | Requires macOS 26 and Apple silicon. BetterWispr supports macOS 14+ and Intel. Decide whether to add a fallback recognizer for older systems. |
| Release notes and changelog | Done | `docs/release-notes/<version>.md`, embedded in the appcast (Markdown) and used for the GitHub release. |
| Uninstall guide | Missing | Document where Wisp keeps data (`~/Library/Application Support/Wisp`) and how to remove permissions. |

## 5. Commerce

| Item | Status | Evidence / next step |
|---|---|---|
| Pricing model | Decided | $9 one-time. No add-ons, bumps or upsells for now. |
| License keys and activation | Held | Needed so a bought installer can't simply be shared. Plan: offline Ed25519-signed keys issued at checkout and verified on the Mac, so no activation server and no network for licensing. |
| Checkout and payments | Missing | Pick a merchant of record (e.g. Paddle, Lemon Squeezy, Gumroad). |
| Trial | Held | Plan: time-limited (e.g. 7 days), enforced locally. |
| Refund policy | Missing | Write it before launch. |
| Terms of service and EULA | Missing | Needed at checkout. |
| Privacy policy | Missing | BetterWispr publishes one at `/privacy`. Wisp needs one that matches section 6. |
| Support contact | Done | support@trillium.one: *Send Feedback…* (menu bar and Settings) and the website's footer, terms and privacy pages. |
| Landing page and download page | Missing | Lead with live insertion and "nothing leaves your Mac". |

## 6. Privacy claims and telemetry (keep claims true)

**Held** (2026-10-13) along with distribution. When Sparkle or licensing ships, reword the README and landing page to "Your voice and text never leave your Mac. Wisp only checks for updates." Also planned: a history retention setting (e.g. keep 7 days, or off), since history holds dictated text in plain JSON.

| Item | Status | Evidence / next step |
|---|---|---|
| "No network code" | Retired | No longer true from the release after 0.2.0: Sparkle checks for updates, and the optional email box sends the typed address. The README says so. |
| Update checks | Done | README Privacy names all three network requests. Reword the website's Wisp privacy page when the first build with updates ships. |
| Opt-in crash reports | Done | Settings → *Keep crash reports* (off by default): MetricKit crash and hang reports kept in `~/Library/Application Support/Wisp/CrashReports` (newest 10). Nothing is sent; the person attaches them with Send Feedback. Turning it off deletes them. |
| Unreadable state.json | Done | Moved aside as `state.unreadable-<date>.json`, never overwritten; missing keys load as defaults. |
| Analytics on the Analytics tab | Done | Stays local in `state.json`. Numbers only, no text. |
| Diagnostics recordings | Done | Off by default. Say clearly that recordings include audio. |

Once the product makes any network request, update the README "Privacy" section and the landing page to match. Do not claim "no network" for a build that does not have it.

## 7. Engineering checks before each release

- [ ] `./scripts/test-core.sh` passes (run here).
- [ ] `./scripts/test-xctest.sh` passes: builds and runs the XCTest suite here against a stand-in XCTest. `swift test` in Xcode remains the reference when available.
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
| Cleanup levels | Done | None / Standard / Smart in Settings. |
| Per-app writing style | Missing | Map bundle IDs to casual or formal. |
| Learn from corrections | Missing | Prompt after a manual fix; reuse `Vocabulary.correct`. |
| Custom shortcut with F-keys | Partial | `Shortcut` validation exists. Confirm F-keys are accepted. |
| Hold-to-talk and toggle | Done | Both supported. |
| Notetaker (meetings) | Done | Ships in the same $9 product. |
| Offer notes when a call starts | Built (2026-10-20) | `CallWatch` + `CallOffer`; verify with FaceTime, Meet in Safari/Chrome, Zoom and Teams. |
| Note titles from the calendar | Built (2026-10-20) | `MeetingCalendar`, off by default; verify the permission prompt, a denial, and an event with invitees. |
| Side utility (coding agents, sticky notes) | Deferred | See [docs/side-utility-prd.md](side-utility-prd.md). Shelve until dictation sells. |

## 9. Decisions needed from you

1. ~~Pricing model~~ Decided: $9 one-time.
2. Whether to support macOS 14/15 and Intel with a fallback recognizer, or keep macOS 26 and Apple silicon.
3. ~~Whether to add a third-party engine~~ Decided 2026-10-20: Parakeet v3 via FluidAudio as the optional Accurate model, default on once downloaded (38% fewer word errors than Apple in [evals/engines.md](../evals/engines.md)). See [speech-engine-plan.md](speech-engine-plan.md).
4. Merchant of record and installer format.
