#!/usr/bin/env python3
# Pauses between words inside a sentence, across Diagnostics sessions: how many a shorter auto-insert pause would cut.
# Usage: scripts/pause-gaps.py [~/Library/Application Support/Wisp/Diagnostics]
import json, os, sys
root = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Library/Application Support/Wisp/Diagnostics")
gaps = []; sessions = 0; events = set()
for d in sorted(os.listdir(root)):
    p = os.path.join(root, d, 'events.jsonl')
    if not os.path.exists(p): continue
    sessions += 1
    last_t = None; last_text = None
    for line in open(p):
        e = json.loads(line); events.add(e.get('event'))
        if e.get('event') in ('commit', 'raw', 'insert'): last_t = None; last_text = None; continue
        if e.get('event') != 'text': continue
        text = e.get('text', '')
        # Only moments when new words arrive; the gap since the previous new words is a pause mid-sentence.
        if last_text is not None and len(text.split()) > len(last_text.split()) and last_t is not None:
            gaps.append(e['t'] - last_t)
        if last_text is None or len(text.split()) != len(last_text.split()): last_t = e['t']
        last_text = text
gaps.sort()
print("sessions", sessions, "event types", sorted(x for x in events if x))
print("pauses between words inside a sentence:", len(gaps))
for cut in (0.8, 1.0, 1.2, 1.5, 2.0):
    n = sum(g >= cut for g in gaps)
    print(f"  >= {cut}s: {n} ({100*n/max(1,len(gaps)):.1f}%)")
print("  longest:", [round(g,2) for g in gaps[-8:]])
