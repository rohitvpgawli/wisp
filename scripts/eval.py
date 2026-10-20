#!/usr/bin/env python3
"""Scores Wisp's Diagnostics recordings against the read-aloud scripts in evals/scripts.json.

Usage: scripts/eval.py [--since 2026-10-01T17] [--out evals/report.md] [--engine apple|compare]

For each recorded session it finds the script that was read, then measures:
  heard   what Apple's recognizer produced vs. what was said (word error rate, missed words)
  typed   what Wisp inserted vs. what it should have inserted (cleanup, numbers, names, scratch that)
  timing  how long inserting took after each pause, and how long the session stayed open afterwards

--engine compare scores what Apple heard against Parakeet v2 and v3 on the same recordings, cut at the same pauses
(scripts/parakeet-eval.sh), and checks the gate for building the Accurate model (docs/speech-engine-plan.md).
Sessions that typed nothing (cancelled with Esc) are skipped.
"""
import argparse, json, os, re, subprocess, sys
from difflib import SequenceMatcher

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIAG = os.environ.get("WISP_DIAG") or os.path.expanduser("~/Library/Application Support/Wisp/Diagnostics")
FILLERS = re.compile(r"\b(u+m+|u+h+m*|e+r+m*|a+h+|h+m+)\b", re.I)
NUMBERS = {"zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"}

def words(text, drop_fillers=False):
    text = text.replace("[pause]", " ").replace("’", "'").replace("-", "").lower()
    if drop_fillers:
        text = FILLERS.sub(" ", text)
    return re.findall(r"[a-z0-9$:']+", text)

UNITS = {w: i for i, w in enumerate("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split())}
TENS = {w: 10 * i for i, w in enumerate("_ _ twenty thirty forty fifty sixty seventy eighty ninety".split()) if w != "_"}
ORDINALS = {"first": "one", "second": "two", "third": "three", "fourth": "four", "fifth": "five", "sixth": "six", "seventh": "seven", "eighth": "eight", "ninth": "nine", "tenth": "ten"}
SCALES = {"thousand": 1000, "million": 1000000}

def spoken(tokens):
    """Writes numbers one way on both sides, so "$300" and "three hundred dollars", "10:30" and "ten thirty",
    "5th" and "fifth" compare equal. Only what was heard is judged, not how it was formatted."""
    flat = []
    for t in tokens:
        if t.startswith("$") and t[1:]:
            flat += [t[1:], "dollars"]; continue
        m = re.fullmatch(r"(\d+)(st|nd|rd|th)", t)
        if m:
            flat.append(m.group(1)); continue
        flat += [p for p in t.split(":") if p]
    out, current, total, last = [], None, 0, None
    def flush():
        nonlocal current, total, last
        if current is not None or total:
            out.append(str(total + (current or 0)))
        current, total, last = None, 0, None
    for t in flat:
        t = ORDINALS.get(t, t)
        if t in UNITS:
            if last in ("unit", "teen") or (last == "tens" and current % 10): flush()
            current = (current or 0) + UNITS[t]; last = "teen" if UNITS[t] >= 10 else "unit"
        elif t in TENS:
            if last in ("unit", "teen", "tens"): flush()
            current = (current or 0) + TENS[t]; last = "tens"
        elif t == "hundred" and current is not None:
            current *= 100; last = "hundred"
        elif t in SCALES and (current is not None or total):
            total += (current or 0) * SCALES[t]; current = 0; last = "scale"
        else:
            flush()
            out.append(t)
    flush()
    return out

def said(text):
    """Words for judging recognition: fillers dropped, numbers written one way."""
    text = re.sub(r"(?<=\d),(?=\d{3})", "", text)
    text = re.sub(r"(\d)[.:](\d\d)\s*([ap])\.?\s?m\b\.?", r"\1 \2 \3m", text, flags=re.I)
    text = re.sub(r"(?<=\d)\.(?=\d)", " point ", text)
    text = re.sub(r"\b([ap])\.\s?m\b\.?", r"\1m", text, flags=re.I)
    return spoken(words(text, True))

def join_compounds(ref, hyp):
    """Treats spelling variants of compounds as equal: "back end"/"backend", "stand-up"/"standup"."""
    joined, i, refs = [], 0, set(ref)
    while i < len(hyp):
        if i + 1 < len(hyp) and hyp[i] + hyp[i + 1] in refs and hyp[i] not in refs:
            joined.append(hyp[i] + hyp[i + 1]); i += 2
        else:
            joined.append(hyp[i]); i += 1
    return joined

def align(ref, hyp):
    """Word error rate plus the words missed, swapped and added, from a word-level alignment."""
    hyp = join_compounds(ref, hyp)
    matcher = SequenceMatcher(a=ref, b=hyp, autojunk=False)
    missed, added, swapped, errors = [], [], [], 0
    for op, i1, i2, j1, j2 in matcher.get_opcodes():
        if op == "delete":
            missed += ref[i1:i2]; errors += i2 - i1
        elif op == "insert":
            added += hyp[j1:j2]; errors += j2 - j1
        elif op == "replace":
            swapped.append(f"{' '.join(ref[i1:i2])} → {' '.join(hyp[j1:j2])}"); errors += max(i2 - i1, j2 - j1)
    return errors / max(1, len(ref)), missed, added, swapped

def sentences(text):
    return [t.strip() for t in re.split(r"(?<=[.!?])\s+", text) if t.strip()]

def best_script(text, scripts):
    scored = [(SequenceMatcher(a=words(sc["say"], True), b=words(text, True)).ratio(), sc) for sc in scripts]
    return max(scored, key=lambda pair: pair[0])

def assign(units, scripts):
    """Labels each unit with the script it belongs to. A unit that matches nothing well (a fragment like
    "Scratch that.") joins the script before it."""
    labels, previous = [], None
    by_id = {sc["id"]: sc for sc in scripts}
    def overlap(unit, script):
        return len(set(words(unit, True)) & set(words(script["say"], True))) / max(1, len(set(words(unit, True))))
    for unit in units:
        score, script = best_script(unit, scripts)
        # A sentence is part of a script if its words mostly appear in it. One that fits the script being read
        # stays with it, even if another script shares the sentence.
        if previous is not None and overlap(unit, by_id[previous]) >= 0.6:
            label = previous
        else:
            label = script["id"] if overlap(unit, script) >= 0.6 or score >= 0.5 else previous
        labels.append(label); previous = label
    return labels

def session_groups(folder, path, scripts):
    """Scores a session script by script, whether each script was its own dictation or several were read in one go."""
    events = [json.loads(line) for line in open(os.path.join(path, "events.jsonl"))]
    # A session that typed nothing was cancelled (Esc). One that ends quietly after typing also logs "cancel".
    if not any(e.get("event") in ("insert", "unplaced") for e in events): return []
    end = events[-1]["t"] if events else 0
    heard = [e for e in events if e.get("event") == "text" and e.get("final")]
    typed = ""
    inserts = []
    for e in events:
        if e.get("event") == "insert":
            typed += e["piece"]; inserts.append(e["t"])
        elif e.get("event") == "undo" and e.get("removed") and typed.endswith(e["text"]):
            typed = typed[: -len(e["text"])]
    dropped = [e["text"] for e in events if e.get("event") == "dropped"]
    by_id = {sc["id"]: sc for sc in scripts}
    groups = {}
    for e, label in zip(heard, assign([e["text"] for e in heard], scripts)):
        if label is None: continue
        g = groups.setdefault(label, {"folder": folder, "script": by_id[label], "heard": "", "typed": "", "delays": [], "dropped": [], "last_heard": 0})
        g["heard"] = (g["heard"] + " " + e["text"].strip()).strip()
        g["last_heard"] = e["t"]
    typed_sentences = sentences(typed)
    for sentence, label in zip(typed_sentences, assign(typed_sentences, scripts)):
        if label in groups:
            groups[label]["typed"] = (groups[label]["typed"] + " " + sentence).strip()
    for g in groups.values():
        after = [t for t in inserts if t >= g["last_heard"]]
        if after: g["delays"].append(after[0] - g["last_heard"])
    ordered = sorted(groups.values(), key=lambda g: g["last_heard"])
    for i, g in enumerate(ordered):
        g["open_after"] = end - inserts[-1] if i == len(ordered) - 1 and inserts else None
    if ordered: ordered[-1]["dropped"] = dropped
    return ordered

PARAKEET = ("parakeet-v2", "parakeet-v3")
# A short piece Parakeet isn't sure of is noise, like the tail after the last sentence. Apple's own rule is 0.4 for
# up to 2 words (SpeechSession.noiseConfidence); Parakeet scores higher on noise, so its bar is higher.
NOISE_CONFIDENCE, NOISE_WORDS = 0.7, 3

def parakeet_heard(engine, folders, since):
    """What Parakeet heard in each session, cut at Wisp's pauses, with noise pieces dropped."""
    model = engine.split("-")[1]
    cache = os.path.join(ROOT, ".build", "parakeet-eval", model)
    if any(not os.path.isfile(os.path.join(cache, f + ".json")) for f in folders):
        subprocess.run([os.path.join(ROOT, "scripts", "parakeet-eval.sh"), "--model", model, "--since", since, "--diag", DIAG], check=True, stdout=sys.stderr)
    heard = {}
    for f in folders:
        data = json.load(open(os.path.join(cache, f + ".json")))
        pieces = [s for s in data["segments"] if s["text"] and not (s["confidence"] < NOISE_CONFIDENCE and len(words(s["text"])) <= NOISE_WORDS)]
        heard[f] = {"units": [u for s in pieces for u in sentences(s["text"])], "ms": [s["milliseconds"] for s in pieces]}
    return heard

def lost_sentences(say, heard):
    """Sentences of the script that mostly didn't come through (under half their words heard)."""
    got = set(said(heard))
    parts = [said(p) for p in sentences(say.replace("[pause]", " "))]
    return sum(1 for p in parts if p and sum(w in got for w in p) / len(p) < 0.5)

def compare(scripts, folders, since):
    """Apple vs Parakeet on the same sessions: recognition word error rate and lost sentences, script by script."""
    engines = ("apple",) + PARAKEET
    by_id = {sc["id"]: sc for sc in scripts}
    heard = {e: {} for e in engines}   # (folder, script id) -> text
    for folder in folders:
        for g in session_groups(folder, os.path.join(DIAG, folder), scripts):
            heard["apple"][(folder, g["script"]["id"])] = g["heard"]
    folders = sorted({f for f, _ in heard["apple"]})
    timings = {}
    for engine in PARAKEET:
        result = parakeet_heard(engine, folders, since)
        timings[engine] = sorted(ms for r in result.values() for ms in r["ms"])
        for folder, r in result.items():
            for unit, label in zip(r["units"], assign(r["units"], scripts)):
                if label is None: continue
                key = (folder, label)
                heard[engine][key] = (heard[engine].get(key, "") + " " + unit).strip()
    keys = sorted(set().union(*(h.keys() for h in heard.values())))
    # Unrelated speech can be matched to a script loosely; a reading counts only if some engine got most of it.
    keys = [k for k in keys if min(align(said(by_id[k[1]]["say"]), said(heard[e].get(k, "")))[0] for e in engines) < 0.5]
    if not keys:
        return None
    scores = {e: [] for e in engines}
    lost = {e: 0 for e in engines}
    lines = []
    for key in keys:
        script = by_id[key[1]]
        lines += [f"## {script['id']}. {script['title']}  ·  session {key[0]}", f"- **Said:** {script['say'].replace(' [pause]', ' ⏸')}"]
        for e in engines:
            text = heard[e].get(key, "")
            wer, missed, added, swapped = align(said(script["say"]), said(text))
            gone = lost_sentences(script["say"], text)
            scores[e].append(wer); lost[e] += gone
            detail = (f"; missed {missed}" if missed else "") + (f"; misheard {swapped}" if swapped else "") + (f"; extra {added}" if added else "")
            lines.append(f"- **{e}** ({wer:.0%}{', ' + str(gone) + ' sentence(s) lost' if gone else ''}): {text or '(nothing)'}" + (f"\n  - {detail[2:]}" if detail else ""))
        lines.append("")
    mean = {e: sum(v) / len(v) for e, v in scores.items()}
    best = {e: sum(1 for i in range(len(keys)) if scores[e][i] == min(scores[x][i] for x in engines)) for e in engines}
    def gate(e):
        cut = 1 - mean[e] / mean["apple"] if mean["apple"] else 0
        ok = cut >= 0.3 and lost[e] == 0
        change = f"{cut:.0%} fewer" if cut >= 0 else f"{-cut:.0%} more"
        return f"{'passes' if ok else 'fails'} ({change} word errors than Apple, {lost[e]} sentence(s) lost)"
    median = lambda v: f"{v[len(v) // 2]} ms" if v else "—"
    summary = [
        "# Wisp engine comparison: what each recognizer heard",
        f"Scored: {len(keys)} script readings from {len(folders)} sessions. Numbers count as heard however they're written (\"$300\" = \"three hundred dollars\"); fillers are ignored.",
        "",
        "| | " + " | ".join(engines) + " |",
        "|---|" + "---|" * len(engines),
        "| Recognition accuracy | " + " | ".join(f"{1 - mean[e]:.0%} (WER {mean[e]:.1%})" for e in engines) + " |",
        "| Sentences lost | " + " | ".join(str(lost[e]) for e in engines) + " |",
        "| Best or tied on | " + " | ".join(f"{best[e]}/{len(keys)}" for e in engines) + " |",
        "| Median time per sentence | live | " + " | ".join(median(timings[e]) for e in PARAKEET) + " |",
        "",
        "Gate for building the Accurate model (at least 30% fewer word errors than Apple, no lost sentences):",
    ] + [f"- {e}: {gate(e)}" for e in PARAKEET] + [""]
    return "\n".join(summary + lines)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--since", default="", help="only sessions whose folder name sorts after this, e.g. 2026-10-01T17")
    parser.add_argument("--out", default="", help="also write the report to this file")
    parser.add_argument("--scripts", default=os.path.join(ROOT, "evals", "scripts.json"), help="the scripts that were read aloud")
    parser.add_argument("--engine", default="apple", choices=["apple", "compare"], help="compare: Apple vs Parakeet v2 and v3 on the same recordings")
    args = parser.parse_args()
    scripts = json.load(open(args.scripts))
    folders = sorted(f for f in os.listdir(DIAG) if f > args.since and os.path.isfile(os.path.join(DIAG, f, "events.jsonl")))
    if args.engine == "compare":
        report = compare(scripts, folders, args.since)
        if not report:
            print("No sessions matched a script. Is “Save recordings for troubleshooting” on, and did you pass the right --since?")
            return 1
        print(report)
        if args.out:
            open(args.out, "w").write(report + "\n")
        return 0
    rows, lines = [], []
    for folder in folders:
        for g in session_groups(folder, os.path.join(DIAG, folder), scripts):
            script = g["script"]
            heard_wer, missed, added, swapped = align(said(script["say"]), said(g["heard"]))
            typed_wer, t_missed, t_added, t_swapped = align(words(script["expect"]), words(g["typed"]))
            exact = g["typed"] == script["expect"]
            rows.append((script["id"], heard_wer, typed_wer, exact, g["delays"]))
            timing = f"- Timing: typed {', '.join(f'{d:.1f}s' for d in g['delays']) or '—'} after the last word was recognized"
            if g["open_after"] is not None:
                timing += f"; session closed {g['open_after']:.0f}s after the last insert"
            lines += [
                f"## {script['id']}. {script['title']}  ·  session {folder}",
                f"- **Said:** {script['say'].replace(' [pause]', ' ⏸')}",
                f"- **Heard:** {g['heard']}",
                f"- **Typed:** {g['typed'] or '(nothing)'}",
                f"- **Expected:** {script['expect']}",
                f"- Recognition: {heard_wer:.0%} word errors" + (f"; missed {missed}" if missed else "") + (f"; misheard {swapped}" if swapped else "") + (f"; extra {added}" if added else ""),
                f"- Output: {typed_wer:.0%} word errors" + (f"; missing {t_missed}" if t_missed else "") + (f"; wrong {t_swapped}" if t_swapped else "") + (f"; extra {t_added}" if t_added else "") + ("  ✓ exact" if exact else ""),
                timing,
            ]
            if g["dropped"]:
                lines.append(f"- Dropped as noise: {g['dropped']}")
            lines.append("")
    if not rows:
        print("No sessions matched a script. Is “Save recordings for troubleshooting” on, and did you pass the right --since?")
        return 1
    seen = {r[0] for r in rows}
    heard = sum(r[1] for r in rows) / len(rows)
    typed = sum(r[2] for r in rows) / len(rows)
    exact = sum(1 for r in rows if r[3])
    delays = [d for r in rows for d in r[4]]
    summary = [
        "# Wisp dictation eval",
        f"Sessions scored: {len(rows)} (scripts {', '.join(map(str, sorted(seen)))}" + (f"; not recorded: {', '.join(str(sc['id']) for sc in scripts if sc['id'] not in seen)}" if len(seen) < len(scripts) else "") + ")",
        f"- **Recognition accuracy:** {1 - heard:.0%} (average word error rate {heard:.1%})",
        f"- **Output accuracy:** {1 - typed:.0%} (average word error rate {typed:.1%}); exact matches {exact}/{len(rows)}",
        f"- **Time to text:** median {sorted(delays)[len(delays) // 2]:.1f}s from the last recognized word to typed text (mostly the pause setting)" if delays else "- Time to text: no data",
        "",
    ]
    report = "\n".join(summary + lines)
    print(report)
    if args.out:
        open(args.out, "w").write(report + "\n")
    return 0

if __name__ == "__main__":
    sys.exit(main())
