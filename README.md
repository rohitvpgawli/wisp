# Wisp

A native macOS dictation app that lives in the notch. Hold Fn to speak and release to type, or start a continuous session with Fn + O.

Speech is transcribed on your Mac using Apple’s SpeechAnalyzer and the optional Accurate model. Wisp runs on Apple silicon with macOS 26 or later.

Wisp is free and open source under the [MIT licence](LICENSE).

## Download

**[Download Wisp for Mac](https://github.com/rohitvpgawli/wisp/releases/latest/download/Wisp.dmg)**: signed with Developer ID and notarized by Apple. Open the DMG and drag Wisp to Applications. All releases are on the [Releases page](https://github.com/rohitvpgawli/wisp/releases); more at [quietmachines.fyi/wisp](https://quietmachines.fyi/wisp).

## How it works

- **Hold Fn** and speak. Release Fn to insert your words at the cursor.
- **Press Fn + O** to start continuous dictation. Pause to insert each sentence, then keep talking. Press Fn + O again to finish, or Esc to discard the sentence in progress. Sessions have a 15-minute limit.
- **Press Fn + N** to start the notetaker, and Fn + N again to stop it and write the notes.
- **Press Fn + V** to paste your last dictation again. **Select text and press Fn + R**, then say how to change it ("make this friendlier").
- The notch glows blue and purple as you speak and shows your words live. Click the resting notch to start dictating from the mouse.

A whole session is saved as one entry in History. Review-first and copy-only modes handle one dictation at a time instead.

## Setup

1. Build and open the app. Onboarding guides you through **Microphone** and **Accessibility** access. Accessibility lets Wisp use the Fn shortcuts and type at the cursor.
2. Choose your languages. Wisp installs Apple’s speech model before practice and starts the optional Accurate model download in the same step.
3. If Fn opens a macOS action, set **Press Fn or Globe key to** to **Do Nothing** in **System Settings → Keyboard**.

## Build and run

```sh
./scripts/build-app.sh
open dist/Wisp.app
```

The script builds an arm64 app with the hardened runtime and signs it with the first `Developer ID Application`, `Apple Development`, or self-signed `Wisp Local Signing` identity in your keychain (override with `SIGN_IDENTITY`).

macOS ties Microphone and Accessibility permission to an app's code signature. Without a stable identity the script signs ad hoc and warns: every rebuild then looks like a new app and loses those permissions. If insertion stops working after a rebuild, remove Wisp from the Accessibility list (`tccutil reset Accessibility studio.wisp.mac`) and grant it again.

### Release

```sh
xcrun notarytool store-credentials wisp-notary --apple-id <you> --team-id <TEAMID>   # once
SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" VERSION=0.2.0 ./scripts/release.sh
```

Runs the core checks, signs with a secure timestamp, notarizes, staples, and writes `dist/Wisp-<version>.zip`.

## Tests

```sh
./scripts/test-core.sh
```

Compiles the `WispCore` sources with `scripts/test-core.swift` and runs its behavioral checks without XCTest (Command Line Tools ship without it). XCTest versions live in `Tests/WispCoreTests` for full Xcode environments (`swift test`).

## Features

- Live on-device English transcription; the microphone opens instantly and buffers while the model loads, so the first words aren't lost.
- Auto-stop on pause using Apple's voice-activity detector and transcript progress, with a ring that fills as the pause approaches; adjustable from 1 to 4 seconds.
- Paste-based insertion that works in native, Chrome and Electron apps; refuses password fields and won't type if you switched apps mid-sentence. Your clipboard is restored afterwards.
- Every shortcut is Fn: hold Fn to talk, Fn + O continuous, Fn + N notetaker, Fn + V paste last dictation, Fn + R command mode on selected text.
- **Evals**: read the scripts in `evals/scripts.json` with recordings on, then `scripts/eval.py` scores what Apple heard and what Wisp typed.
- **Cleanup** (None / Standard / Smart): Standard removes fillers and stutters and formats numbers by simple, instant rules that never change your meaning. After each sentence the notch shows what changed: removed words crossed out, replacements (formatted numbers, corrected names) in purple. None keeps your exact words; Smart also uses Apple's on-device AI to resolve self-corrections ("Friday, no wait, Thursday").
- **Nothing lost**: if a sentence can't be typed (no text field in focus, Accessibility off, or the app didn't take it), Wisp keeps it and shows it in the notch with *Copy text* instead of saying "Inserted".
- **"Scratch that"** removes the sentence Wisp just typed, only after confirming the text is exactly what it inserted.
- **Speaks tech out of the box**: about 270 built-in names and acronyms (GitHub, Kubernetes, Next.js, OAuth, CI/CD…) are spelled right, "get status" becomes "git status", and everyday words like slack or react are left alone.
- **Your own words**: add names and terms in the Dictionary; near-miss spellings snap to them ("Kubernetis" → "Kubernetes").
- Whole-phrase snippets and opt-in spoken punctuation.
- **Analytics**: time saved versus typing, words dictated, things fixed for you, measured speaking pace, words per day, and a 28-day activity grid with your streak. Speaking time is measured per sentence, so thinking pauses don't count.
- Local history (last 100 sessions), microphone picker, sound cues, launch at login.

## Privacy

History, dictionary, snippets and the daily counts behind Analytics (numbers only, no text) are stored as local JSON at `~/Library/Application Support/Wisp/state.json`. Audio is processed in memory and discarded. The one exception is **Save recordings for troubleshooting** (off by default): it keeps each session's audio, exactly as the recognizer heard it, plus a log of recognizer events in `~/Library/Application Support/Wisp/Diagnostics`, limited to the last 20 sessions. Crash reports are kept only if you turn on *Keep crash reports*, stay on your Mac, and are attached only when you choose *Send Feedback…*, which opens an email you send yourself. Wisp has no telemetry and never sends your audio or text anywhere. It makes three kinds of network request, each for one job: onboarding downloads the speech models from Apple and Hugging Face; release builds check `quietmachines.fyi/wisp/appcast.xml` once a day for a new version (Sparkle; the request carries only the Wisp and macOS versions, and Settings → *Install updates automatically* turns it off); and the email step at the start of the welcome guide sends the address you type (and nothing else) to the Wisp updates list on quietmachines.fyi; if the Mac is offline then, it's sent on a later launch.

## Diagnostics

```sh
log stream --predicate 'subsystem == "studio.wisp.mac"'
```

## Status

Development alpha. A posted paste is not proof an editor accepted the text, so compatibility needs live testing across apps (Notes, Chrome/Gmail/Docs, Slack, Discord, VS Code, Terminal). Up to two languages can be chosen in Settings, but only English has been evaluated; no AI rewriting, voice editing, or context awareness yet. The go-live checklist is in [docs/go-live-checklist.md](docs/go-live-checklist.md).

## Licence

MIT. See [LICENSE](LICENSE). Third-party components are listed in [Resources/ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt).
