# Plan: a downloadable accurate speech model (Parakeet)

Status: proposal, 2026-10-20. Answers decision 3 in [go-live-checklist.md](go-live-checklist.md) ("whether to add a third-party engine").

## What prompted this

Wisp still mishears some words, especially when the speaker talks fast. BetterWispr ([site](https://betterwispr.com), [repo](https://github.com/opennookorg/betterwispr)) offers downloadable models besides Apple's: NVIDIA Parakeet TDT 0.6B v2/v3 through [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0, CoreML on the Neural Engine) and Whisper large-v3-turbo through WhisperKit. Parakeet is the one that matters for dictation. Whisper is about 3× the download, slower, and known to invent text over silence.

## What we measured (2026-10-20)

FluidAudio 0.17.5's CLI was built here with Command Line Tools only (no Xcode needed). The 20 Diagnostics recordings in `~/Library/Application Support/Wisp/Diagnostics` were run through Parakeet v2 (English) and v3 (25 European languages), then compared with what Apple's recognizer produced in the same sessions. Nine sessions have real speech; the rest were cancelled within a few seconds.

There's no ground truth for these recordings, so this is a reading of the differences, not a word error rate.

| Said (best judgement) | Apple | Parakeet v2 | Parakeet v3 |
|---|---|---|---|
| fixed the onboarding **bug** | onboarding **bog** | bug | bug (once "bob") |
| fixed the **sign-up** issue | **sign off** issue | sign-up | sign-up |
| **Hey team**, quick update | **18**, quick update | Hey team | Hey team |
| …by Friday? Thanks so much. | …by Friday? **It's a dial.** Thanks… | correct | correct |
| **Apify** provides $5 | **amplify** provides $5 | Appify | Appy |
| build a voice in **ElevenLabs** | 11 labs | Eleven Labs | 11 labs |
| one from **Seedance 2.5** | Seed Dance 2.5 | Seat Dance to point five | Seed Dance 2.5 |
| **Beta** invites go out | Beta invites **Go** out | **Meta** invites | Beta invites |
| 480 pixel hook | 480 pixel, hook | four eighty pixel hook | 480 pixel hook |

- Parakeet fixed every plain-English mishearing Apple made in this set (bog, sign off, "18", the invented "It's a dial").
- Brand names are a toss-up for every engine. Dictionary rules (`TechVocabulary`, `Vocabulary.correct`) stay necessary.
- Parakeet keeps "um" and "uh", which `Formatting.clean` already removes. It also writes down background chatter after the speaker stops (the mic-check session), so it needs the same noise rule Apple's output has.
- v3 handles numbers better than v2 ("480", "V6", "2.5"). v2 is a little faster.

Speed and size, on this Mac:

| | Parakeet v2 | Parakeet v3 |
|---|---|---|
| One sentence (2.7–10 s of audio) | ~55 ms | ~50–65 ms |
| 51 s of audio | 0.23 s | 1.6 s |
| Memory while loaded | ~110 MB | ~110 MB |
| Download | 445 MB | 471 MB |
| Licence | CC-BY-4.0 (commercial use with attribution) | same |

FluidAudio's acoustic vocabulary boosting (`--custom-vocab`) was also tried with ElevenLabs, Seedance, Apify, Next.js and others. Without guards it rewrote ordinary words ("Let's" → "Next.js", "really" → "Riley") and garbled whole sentences, even at 0.85 similarity. BetterWispr only accepts a boosted word if the original was misspelled and looks like the term. Not for the first version.

Side finding: `SpeechSession.finish` closes the Diagnostics recorder before `Model` inserts the last sentence, so a session's final insert never appears in `events.jsonl`. It made two sessions look like lost words when they weren't. Fix in phase 0.

## The design: Apple streams, Parakeet decides

Keep everything that works today. Apple's `SpeechTranscriber` still drives the live text in the notch and the pause detection (`Endpointing`). The only change is at the moment a sentence is committed:

1. `SpeechSession` keeps the session's 16 kHz mono samples. `AudioBridge` already converts to the analyzer format, so this is a copy of what it yields.
2. On `commitUtterance()`, it slices the audio from the previous cut to now. The cut lands inside the pause that ended the sentence, so no word is split.
3. Parakeet transcribes the slice (~55 ms) and its text becomes the sentence. Apple's text is used instead when Parakeet fails, times out (400 ms), returns nothing, or the language isn't one it supports.
4. The rest of the pipeline (`TextProcessor`, dictionary, `TechVocabulary`, insertion, receipt) is unchanged.

Time to text grows by about 55 ms on a 1.5 s pause. The live view can differ slightly from what lands; the receipt already shows what changed.

Why hybrid and not Parakeet alone: Parakeet has no built-in streaming live text or voice activity. Rebuilding both would mean redoing the endpointing that the evals tuned, for no accuracy gain.

## Phases

### Phase 0: measure properly (tooling done 2026-10-20; recording pending)
- Done: `tools/parakeet-eval/` (its own `Package.swift` depending on FluidAudio 0.17.5) and `scripts/eval.py --engine compare`, which scores Apple, Parakeet v2 and v3 on the same recordings cut at Wisp's pauses. See [evals/README.md](../evals/README.md).
- Done: scripts 16–22 in `evals/scripts.json` ("Fast:" one breath, coding-agent instructions, your tools, numbers, casual, back-to-back, run-on with names).
- Done: the Diagnostics log stays open after `finish` until the next start or cancel, so the last sentence's `raw` and `insert` are recorded.
- Sanity check on the existing launch-update recordings (4 readings, scripts reconstructed by ear, so indicative only): Apple 86%, Parakeet v2 82%, v3 94% recognition; v2 dropped a whole 10 s sentence once, v3 lost none.
- Result 2026-10-20 ([evals/engines.md](../evals/engines.md), 20 readings of scripts 1–22 in 7 sessions; 8 and 10 not read): recognition accuracy Apple 89% (WER 10.7%), Parakeet v2 93% (7.3%), v3 93% (6.7%); no sentences lost by any engine; best or tied on 10/20, 15/20, 15/20. **Both pass the gate; v3 has 38% fewer word errors than Apple.** On the seven Fast scripts the average WER is Apple 13.9%, v2 9.9%, v3 7.9%.
- What Parakeet fixed: "we factor the art module… against Maine" → "Refactor the … module … against main", "get pull … get Hub" → "git pull … GitHub", "MRI" → "MRR", "neck sprint" → "next sprint", "for screen" → "first screen".
- What no engine gets: brand names (ElevenLabs → "11 laps", Seedance, Apify, Vercel → "Warcell"/"Worcel", Supabase → "superbase"). Wisp's `TechVocabulary` and near-miss vocabulary fix some of Apple's spellings after recognition; Parakeet's misspellings differ, so phase 1 must score what Wisp *types* from Parakeet's text, not just what it heard, and add its variants.
- v3 sometimes writes numbers as words ("four fifteen", "twelve hundred dollars"); the number rules must handle that before it's typed.
- **Gate:** build phase 1 only if Parakeet cuts recognition WER by at least 30% relative and drops no sentence. Otherwise stop and spend the time on rules and the dictionary.

### Phase 1: "Accurate" model in dictation (built 2026-10-20; live check pending)
Decided: FluidAudio accepted as the one dependency; Accurate is the default once downloaded; offered in the welcome guide's speech step and in Settings → Recording. Not done from the list below: hash check of the download (FluidAudio's loader validates the Core ML files; a failed load deletes the model) and unloading under memory pressure.
- Add FluidAudio pinned to an exact version. Update CLAUDE.md's "no third-party dependencies" line to name it as the one exception.
- `ParakeetEngine` (actor, `Wisp` target): download from Hugging Face into `Application Support/Wisp/Models/` with progress, resume and a hash check; load once at launch and keep warm; unload under memory pressure.
- Pure logic in `WispCore` with checks in `scripts/test-core.swift` and `Tests/WispCoreTests`: `EngineChoice.pick(apple:parakeet:)` (fallback rules, noise rule for ≤2 low-confidence words) and the audio-slice bookkeeping.
- Settings → Speech: **Built in (Apple)** / **Accurate (Parakeet, 470 MB download)**, with download progress and a delete button. Onboarding gets one optional step after the speech-model step.
- Language routing: English and the 25 European languages go to Parakeet v3 (or v2 if phase 0 shows it wins on English); Hindi and `mul-IN` stay on Apple.
- Diagnostics records both engines' text per sentence so later evals compare them on real speech.
- Cleanup level None should still remove Parakeet's "um/uh", since Apple never produced them.

### Phase 2: notetaker and import (built 2026-10-20; live meeting check pending)
Result on a 17-minute import: transcription ~4 s with Parakeet vs ~15 s with Apple; "Kubernetes" 4/0, "git status" 2/0, "GitHub" 8/2. A meeting is re-read only when its recording is kept (*Attach the recording*, on by default).
- Import a recording: run Parakeet instead of `SpeechAnalyzer.analyzeSequence` when installed (30–200× real time, timestamps per word).
- Meetings: keep Apple live; re-transcribe each side's audio file with Parakeet at stop, before `NotesWriter` runs. Both sides are already saved as `You.m4a` / `Others.m4a`.

### Phase 3: words you use
- Dictionary terms to Parakeet's vocabulary boosting, with BetterWispr-style guards (only replace a word the spell checker rejects, resemblance ≥ 0.75), and only if the eval shows a net gain.
- Learn from corrections (go-live checklist section 8).

### Phase 4: premium polish (already on the checklist)
Sparkle auto-update and DMG, per-app writing style, and a landing page that shows real before/after lines from the eval ("onboarding bog" → "onboarding bug").

## Decisions for you
1. Accept FluidAudio as Wisp's one third-party dependency (Apache-2.0, pinned)?
2. Default engine once downloaded: Accurate (recommended) or keep Apple as the default?
3. Offer the download in onboarding, or only in Settings?
