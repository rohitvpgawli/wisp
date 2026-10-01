# Dictation evals

Read the scripts in `scripts.json` aloud with **Save recordings for troubleshooting** on, one session per script, then score them:

```sh
scripts/eval.py --since 2026-10-01T17 --out evals/report.md
```

`--since` is a Diagnostics folder name prefix (UTC); sessions before it are ignored. Each session is matched to the script it sounds like, so order doesn't matter and retakes are fine (each is scored).

- **Recognition** compares what Apple's recognizer heard with the script, ignoring fillers, case and punctuation.
- **Output** compares what Wisp typed with `expect`; "exact" also requires matching punctuation and capitals.
- `[pause]` in a script means stop for about two seconds, so the sentence is inserted before you continue.
