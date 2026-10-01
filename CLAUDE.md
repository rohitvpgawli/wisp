# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Wisp is a macOS (26+, Apple silicon) menu-bar dictation app: a global shortcut opens a notch HUD, Apple's on-device SpeechAnalyzer transcribes, and each sentence is pasted into the frontmost app when the speaker pauses. Swift Package, no third-party dependencies.

## Commands

```sh
./scripts/build-app.sh          # release build → dist/Wisp.app (signed, hardened runtime)
open dist/Wisp.app
./scripts/test-core.sh          # behavioral checks for WispCore (no XCTest needed)
swift build --arch arm64 --cache-path "$PWD/.build/cache" --disable-sandbox   # quick debug compile
log stream --predicate 'subsystem == "studio.wisp.mac"'                        # app logs
./scripts/replay.sh <Diagnostics session dir> [--locales en-US,hi-IN] [--no-detector]   # re-transcribe a recording
```

- The dev Mac has **Command Line Tools only, no Xcode**. Consequences:
  - XCTest is unavailable, so `swift test` doesn't run here. `scripts/test-core.sh` compiles `Sources/WispCore/*.swift` together with `scripts/test-core.swift` into one executable. There is no per-check filter; failures print `FAIL <name>`. When adding core behavior, add a check to `scripts/test-core.swift` **and** mirror it in `Tests/WispCoreTests` for Xcode environments (`swift test --filter <TestCase>`).
  - SwiftUI's `@State` macro can't be expanded (missing SwiftUIMacros plugin). Use the project alias `@ViewState` (`typealias ViewState = SwiftUI.State` in `App.swift`).
- Release/notarization: `SIGN_IDENTITY="Developer ID Application: …" ./scripts/release.sh` (needs a `wisp-notary` notarytool keychain profile).
- Debug builds only (`.build/out/Products/Debug/Wisp`):
  - `-WispSnapshot <dir>` renders every notch state, plus a frame sequence of the line-glide animation, to PNGs off-screen, then quits. Use this to check UI changes visually; `screencapture` lacks permission here.
  - `-WispPreview listening` shows a notch state without the microphone.
  - `-WispCleanupEval YES` prints smart-cleanup before/after and latency for tricky sentences; `-WispSnapshotPages <dir>` renders the Dictionary and Settings tabs.
  - `-WispSnapshotAnalytics <dir>` renders the Analytics tab with synthetic usage, in light and dark mode, off-screen. `Model.persistenceDisabled` keeps that fake data out of `state.json`.

## Signing and permissions (read before debugging "it doesn't insert")

macOS TCC binds Microphone/Accessibility grants to the code signature. `build-app.sh` prefers a Developer ID / Apple Development identity, then a self-signed **"Wisp Local Signing"** certificate in the login keychain, then ad hoc (with a warning). With ad hoc signing every rebuild invalidates permissions.

The app logs `Accessibility trusted: true|false` at launch. If it's false while System Settings shows Wisp enabled, the stored TCC requirement is stale. tccd logs `SecStaticCodeCheckValidity … status: -67050` in that case. Fix with `tccutil reset Accessibility studio.wisp.mac` and re-grant; toggling the existing row doesn't help. Only one copy of the app should exist, because same bundle ID with different signatures fights over the entry.

## Architecture

Two targets: **`WispCore`**, pure Foundation logic that is fully testable, and **`Wisp`**, the app, which uses AppKit, SwiftUI, Speech and AVFoundation.

### WispCore
- `TextProcessor.process` is the text pipeline applied to each recognized sentence, in this order:
  1. Reject fragments with no letters or digits (`hasWords`).
  2. `Segmenting.tidy` collapses recognizer punctuation artifacts.
  3. Whole-utterance snippet match, returned verbatim.
  4. Optional `Formatting.clean`: fillers, times, amounts, weekday corrections.
  5. Dictionary replacements (whole-word).
  6. Opt-in spoken punctuation commands, with `literally` escapes.
- `Endpointing.decide` is the hands-free auto-stop rule. It is the single source of truth for when a pause ends a sentence and when a silent session is dismissed. `NoiseGate` is a level-based fallback used only when Apple's speech detector isn't reporting.
- `Languages` picks between per-language recognizers by confidence. `CleanupCheck` guards AI cleanup output: no introduced words, no gutting. `VoiceCommands.isUndo` matches "scratch that". `Vocabulary.correct` snaps near-miss spellings to dictionary terms (spell-checker-known words are never touched). `Receipt.marks` diffs said vs inserted for the receipt (removed struck, added in purple) and `Receipt.fixCount` feeds the "Fixed for you" Analytics count; `Fillers` is shared by cleanup and the live view.
- `TechVocabulary` is the built-in dictionary (~270 tech names/acronyms, misheard phrases like "next js", and "get status" → "git status"). Terms that double as English words (`everyday`: slack, react, rest…) are only fixed in clear phrases. macOS's spell checker accepts lowercase brand names, so it can't be used to decide this.
- `Usage` holds Analytics math over per-day `DayUsage` counts: time saved compares typing at 40 wpm with measured speaking time; untimed (backfilled) words assume 150 wpm.
- `Segmenting.piece` / `Joining.separator` control how consecutive sentences join in the same field: spacing, and a late period re-attached to the previous sentence.

### App
- **`Model`** (`@MainActor ObservableObject`) owns the state machine (`Phase`: ready → preparing → listening → finishing → delivered/review/recovery) and session logic.
  - **Shortcut:** press starts a session. Releasing after `holdThreshold` (0.5 s) means push-to-talk, so it finishes. A quick tap means hands-free. A second press finishes; Esc cancels back to the idle pill.
  - **Continuous mode** (when neither review nor copy-only is on): the endpointing loop calls `commitSentence` on each pause. That calls `SpeechSession.commitUtterance()` → `TextProcessor` → `insertSentence`, and listening continues. All sentences of a session accumulate in one `Entry` in history, persisted after each sentence.
  - **Cancellation:** async work captures a session `token` (a `UUID`) and bails if it changed. `SpeechSession` does the same with `generation`. Preserve this pattern when adding async steps.
- **`SpeechSession`**:
  - Opens the microphone first (`AudioCapture` actor around `AVAudioEngine`). `AudioBridge` queues buffers while the recognizer loads, then flushes them, so the first words aren't lost.
  - Builds a `SpeechAnalyzer` with `SpeechTranscriber` (`.progressiveTranscription`) plus `SpeechDetector` for voice activity, falling back to transcriber-only if the detector fails to prepare.
  - Runs one `SpeechTranscriber` "lane" per chosen language (max 2) in the same analyzer, with confidence attributes. The live view follows the confident lane; each sentence comes from the most confident one. `mul-IN` is Apple's mixed Indian-languages-plus-English model. Vocabulary hints (`AnalysisContext`) were removed: replay showed `SpeechTranscriber` ignores them; `TechVocabulary` and `Vocabulary.correct` fix names after recognition instead.
  - `commitUtterance()` ends a sentence *without* stopping: it waits for natural finalization, forces `analyzer.finalize(through: nil)` only if needed, and advances a character `cutoff` into the committed text. `onText` reports only text after the cutoff.
- **`SmartCleanup`** is opt-in (Settings → *Fix self-corrections (experimental)*, `Model.aiCorrections`, off by default); default cleanup is rules only. When on, it runs only sentences with a self-correction cue (`CleanupCheck.hasCorrection`) through Foundation Models (`.permissiveContentTransformations`, greedy, 1.5 s timeout, prewarmed). Pipeline order in `Model.process`: snippet → AI correction pass → rules (fillers, stutters, numbers) → dictionary/commands → `TechVocabulary` → near-miss vocabulary (user + built-in terms). `CleanupCheck.accept` rejects output that adds words or drops meaning words (maybe, not, also…). Tune prompts with `-WispCleanupEval` on held-out sentences, not just the examples. Falls back silently when unavailable or for unsupported languages (no Indic languages).
- **`Insertion`** captures the target at sentence start: frontmost pid plus the AX focused element, with `AXManualAccessibility` set so Electron/Chromium expose it. `verify` requires the same app, refuses a provably different field or a secure field. Insertion pastes via the clipboard and a ⌘V `CGEvent` from a private event source, after `waitForModifierRelease`. The person's clipboard is restored after 1.5 s; `pendingRestore` keeps the *original* clipboard across back-to-back pastes.
- **`Hotkeys`** registers one Carbon hotkey (press/release events) plus Esc monitors. `Shortcut` carries `problem` validation, which rejects ⌘-only combinations, Spotlight, Esc, and similar.
- **`AppDelegate`** (`App.swift`) owns the menu bar item and the notch HUD `NSPanel`. **The HUD window is a fixed size and never resizes while visible**: resizing caused a one-frame "drop" glitch. All motion happens inside SwiftUI. Clicks outside the drawn shape pass through by toggling `ignoresMouseEvents` from mouse-move monitors against `visibleRect()`.
- **`NotchView`**: `HUDView`'s static layout functions (`bodyHeight`, `layoutWidth`, `maxBodyHeight`, `textHeight`, `isCompact`) are shared by the view **and** the window/hit-testing math in `AppDelegate`. Change layout through them so both stay in sync.
  - The idle pill is "compact": the camera gap plus two wings sized to the shortcut text.
  - `GlidingText` drives the live-text line slide frame by frame with a critically damped spring curve, because SwiftUI's implicit animation cross-faded the text.
- **`AnalyticsView`** (`Analytics.swift`) is its own sidebar tab and reads `saved.usage`. `Model.tally` updates it after every inserted sentence, using per-sentence speaking time (`sentenceStart` → last evidence), so thinking pauses are excluded. Usage is kept separately from history, so clearing or disabling history doesn't reset it; on first run it is backfilled from history.
- **`Diagnostics`** is an opt-in recorder (Settings → *Save recordings for troubleshooting*). Per session it writes `audio.caf`, in the analyzer's input format, and `events.jsonl` (raw recognizer results, VAD, commits, inserts) to `~/Library/Application Support/Wisp/Diagnostics/<timestamp>/`. It keeps the last 20 sessions. Use it to replay dictation-accuracy problems.

### Persistence
- `~/Library/Application Support/Wisp/state.json`: history (≤100), dictionary, snippets, and `usage` (daily counts for Analytics).
- Preferences live in `UserDefaults`, domain `studio.wisp.mac`. The shortcut is stored as JSON under the key `shortcut`.

## Recognizer facts (verified by replaying recordings)

- `SpeechDetector` (with `reportResults: true`) has never emitted a result in any recording, so auto-stop runs on transcript progress plus the `NoiseGate` level fallback. Between sentences only new words count (`Model.lastWords`), because keyboard clicks pass the level gate and kept sessions open.
- Final results of ≤2 words below 0.4 confidence are noise (".2", "Yeah, baby" from background) and are dropped (`SpeechSession.noiseConfidence`).
- Apple's on-device model resolves single, in-sentence corrections but not ones that span sentences ("Thursday? No, Friday"); `CleanupCheck` rejects outputs that only drop the cue words.
- Languages are parked: `MainView.showsLanguages` hides the picker and the low-confidence language hint is unused; the multi-lane engine is intact.
- Apple's `SpeechTranscriber` drops most fillers itself: none appear in volatile results and only rarely in finals, so filler strikethrough in the live view rarely triggers; the post-insert receipt is where cleanup shows.
- It ignores `AnalysisContext` vocabulary hints. `DictationTranscriber` sometimes gets names right but punctuates worse.
- Speech in a language that isn't selected comes back at ~0.3–0.4 confidence versus ~0.9 normally; `Model.lowConfidence` (0.5) drives the "add your language" hint.

## Product direction

Keep it simple: reliable transcription, sentence-by-sentence insertion, and rule-based cleanup, with the value made visible (receipt, "Fixed for you"). Avoid features that fight the platform's limits. A third-party speech model (e.g. Whisper from Hugging Face) was considered and deferred: Apple's recognizer scores ~0.9 on real recordings, ships with macOS, and streams live. Revisit only if `scripts/replay.sh` evals show consistent misrecognition, by scoring the candidate offline against the same recordings first.

## Go-live gate (not yet passed)

Before selling, all must hold: no lost words in dictation (verify with Diagnostics recordings/evals), fast time-to-text after a pause, verified insertion across common apps, guided first-run permissions, and distribution (Developer ID notarization, auto-update, licensing/payments, opt-in crash reports).
