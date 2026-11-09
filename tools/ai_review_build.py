#!/usr/bin/env python3
"""Writes labels/review/events/<video>.ai_reviewed.json from Claude's clip verdicts (a decisions.json path).

Verdict per clip: status (accepted / practice / no_swing / unsure) plus frame shifts for events in the wrong phase
(null = didn't happen). Events start from SwingNet's proposals (data/sessions/<video>/ipad_v4/swingnet.json).
These labels are AI-made: use them for training or for filter tests, never as the accuracy test set.
  .venv/bin/python tools/ai_review_build.py decisions.json
"""
import json
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
decisions = json.loads(Path(sys.argv[1]).read_text())
by_video = defaultdict(list)
for key, d in decisions.items():
    v, i = key.split(":")
    by_video[v].append((int(i), d))
for v, items in by_video.items():
    sn = {s["swing_id"]: s for s in json.loads((ROOT / f"data/sessions/{v}/ipad_v4/swingnet.json").read_text())["swings"]}
    swings = []
    for i, d in sorted(items):
        p = sn[i]
        events = dict(p["events_ms"])
        for e, shift in d["shift"].items():
            events[e] = None if shift is None else round(events[e] + shift * 1000 / p["fps"])
        swings.append({"swing_id": i, "status": d["status"], "events_ms": events, "proposed_ms": p["events_ms"], "changed": sorted(d["shift"])})
    out = ROOT / f"labels/review/events/{v}.ai_reviewed.json"
    out.write_text(json.dumps({"video": f"{v}.mp4", "method": "AI-reviewed (Claude), not human; SwingNet proposals, only wrong-phase events moved", "swings": swings}, indent=1))
    print(out.name, len(swings))
