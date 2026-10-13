# Wisp

A native macOS dictation app that lives in the notch. Press a shortcut, talk, pause — your words are typed into whatever app you're using, and Wisp keeps listening for the next sentence.

Everything runs on your Mac: speech is transcribed by Apple's on-device SpeechAnalyzer, nothing is sent to a server, and there are no third-party dependencies. SwiftUI + AppKit, Apple silicon, macOS 26 or later.

## How it works

- **Press** your shortcut (default **⌃⌥Space**) and speak. The notch springs open and shows your words live; text the recognizer may still revise is dimmed.
- **Pause** and the sentence is inserted at your cursor. Wisp keeps listening, so you can think, then carry on. Each sentence goes wherever you're typing when you start saying it.
- **Press the shortcut again** to finish now, or **Esc** to discard the sentence in progress. After 20 seconds of quiet the session ends on its own.
- **Hold** the shortcut instead for push-to-talk: release to insert.
- Between sessions the notch rests as a slim pill showing your shortcut for two minutes. Click it to start talking.

A whole session is saved as one entry in History. Review-first and copy-only modes handle one dictation at a time instead.

## Setup

1. Build and open the app (below). Wisp asks for **Microphone** access on first use; macOS may download Apple's English speech model once.
2. Turn on Wisp in **System Settings → Privacy & Security → Accessibility** so it can type into other apps. Copy-only mode works without it.
3. Optionally change the shortcut and pause length in **Settings** (menu bar icon → Settings…).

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
- Configurable global shortcut, with combinations that would break other apps (⌘S, Spotlight) refused.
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

History, dictionary, snippets and the daily counts behind Analytics (numbers only, no text) are stored as local JSON at `~/Library/Application Support/Wisp/state.json`. Audio is processed in memory and discarded. The one exception is **Save recordings for troubleshooting** (off by default): it keeps each session's audio, exactly as the recognizer heard it, plus a log of recognizer events in `~/Library/Application Support/Wisp/Diagnostics`, limited to the last 20 sessions. Crash reports are kept only if you turn on *Keep crash reports*, stay on your Mac, and are attached only when you choose *Send Feedback…*, which opens an email you send yourself. Wisp has no telemetry and no network code; Apple manages speech model downloads.

## Diagnostics

```sh
log stream --predicate 'subsystem == "studio.wisp.mac"'
```

## Status

Development alpha. A posted paste is not proof an editor accepted the text, so compatibility needs live testing across apps (Notes, Chrome/Gmail/Docs, Slack, Discord, VS Code, Terminal). Up to two languages can be chosen in Settings, but only English has been evaluated; no AI rewriting, voice editing, or context awareness yet. The go-live checklist is in [docs/go-live-checklist.md](docs/go-live-checklist.md).
