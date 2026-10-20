# Dictation evals

Read the scripts in `scripts.json` aloud with **Save recordings for troubleshooting** on, then score them:

```sh
scripts/eval.py --since 2026-10-01T17 --out evals/report.md
```

`--since` is a Diagnostics folder name prefix (UTC); sessions before it are ignored. Each sentence is matched to the script it sounds like, so order doesn't matter and retakes are fine (each is scored). Several scripts can be read in one session. Diagnostics keeps only the newest 20 sessions, so read the full set in a handful of sessions (three or four scripts each) and score before dictating much else. Sessions that typed nothing (cancelled with Esc) are skipped.

- **Recognition** compares what the recognizer heard with the script, ignoring fillers, case and punctuation. Numbers count however they're written ("$300" = "three hundred dollars", "10:30" = "ten thirty").
- **Output** compares what Wisp typed with `expect`; "exact" also requires matching punctuation and capitals.
- `[pause]` in a script means stop for about two seconds, so the sentence is inserted before you continue.
- Scripts titled **Fast:** are for the speed you actually talk at. Don't slow down or over-enunciate; stumbles are fine.

## Apple vs Parakeet

```sh
scripts/eval.py --engine compare --since 2026-10-20 --out evals/engines.md
```

Scores what Apple heard against Parakeet v2 and v3 (the downloadable models in [docs/speech-engine-plan.md](../docs/speech-engine-plan.md)) on the same recordings. `scripts/parakeet-eval.sh` cuts each recording where Wisp ended a sentence and transcribes each piece, as Wisp would in the app. The first run builds `tools/parakeet-eval` and downloads each model (~470 MB) to `~/Library/Application Support/Wisp/Models/`; results are cached in `.build/parakeet-eval/`. Short pieces Parakeet is unsure of (under 0.7 confidence, three words or fewer) are dropped as noise.

The report ends with the gate for building the Accurate model: at least 30% fewer word errors than Apple and no lost sentences (a sentence of the script with under half its words heard). Readings no engine got even half right are treated as unrelated speech and left out.
