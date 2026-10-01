#!/usr/bin/env python3
"""Scores Wisp's Diagnostics recordings against the read-aloud scripts in evals/scripts.json.

Usage: scripts/eval.py [--since 2026-10-01T17] [--out evals/report.md]

For each recorded session it finds the script that was read, then measures:
  heard   what Apple's recognizer produced vs. what was said (word error rate, missed words)
  typed   what Wisp inserted vs. what it should have inserted (cleanup, numbers, names, scratch that)
  timing  how long inserting took after each pause, and how long the session stayed open afterwards
"""
import argparse, json, os, re, sys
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
    for unit in units:
        score, script = best_script(unit, scripts)
        # A sentence is part of a script if its words mostly appear in it.
        overlap = len(set(words(unit, True)) & set(words(script["say"], True))) / max(1, len(set(words(unit, True))))
        label = script["id"] if overlap >= 0.6 or score >= 0.5 else previous
        labels.append(label); previous = label
    return labels

def session_groups(folder, path, scripts):
    """Scores a session script by script, whether each script was its own dictation or several were read in one go."""
    events = [json.loads(line) for line in open(os.path.join(path, "events.jsonl"))]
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

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--since", default="", help="only sessions whose folder name sorts after this, e.g. 2026-10-01T17")
    parser.add_argument("--out", default="", help="also write the report to this file")
    args = parser.parse_args()
    scripts = json.load(open(os.path.join(ROOT, "evals", "scripts.json")))
    folders = sorted(f for f in os.listdir(DIAG) if f > args.since and os.path.isfile(os.path.join(DIAG, f, "events.jsonl")))
    rows, lines = [], []
    for folder in folders:
        for g in session_groups(folder, os.path.join(DIAG, folder), scripts):
            script = g["script"]
            heard_wer, missed, added, swapped = align(words(script["say"], True), words(g["heard"], True))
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
