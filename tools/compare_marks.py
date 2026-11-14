#!/usr/bin/env python3
"""Compares my eye marks (data/sheets/claude_frames.json: clip frame numbers per event) with the owner's blind marks.

  python3 tools/compare_marks.py            per-event agreement
  python3 tools/compare_marks.py --clips    also per-clip frame differences (mine minus owner's)
"""
import json
import sys
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parent.parent
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
mine = json.loads((ROOT / "data/sheets/claude_frames.json").read_text())
owner = {f"{m['video']}:{m['swing_id']}": m for m in json.loads((ROOT / "labels/review/blind_new/blind_marks.json").read_text())["swings"]}
clips = {f"{s['video']}:{s['swing_id']}": s for s in json.loads((ROOT / "data/blind_new/blind.json").read_text())["swings"]}
diff = {e: [] for e in EVENTS}
for key, frames in mine.items():
    c, m = clips[key], owner[key]
    row = []
    for e, f in zip(EVENTS, frames):
        if f is None or m["events_ms"].get(e) is None:
            row.append("  -")
            continue
        d = (c["start_ms"] + f * 1000 / c["fps"] - m["events_ms"][e]) * c["fps"] / 1000
        diff[e].append((d, d * 1000 / c["fps"]))
        row.append(f"{d:+3.0f}")
    if "--clips" in sys.argv:
        print(f"{key:16s}", " ".join(row))
print(f"\n{len(mine)} clips. Event: within 2 frames, median |diff| ms, median signed frames (+ = mine later)")
for e in EVENTS:
    if diff[e]:
        print(f"  {e:19s} {sum(round(abs(d)) <= 2 for d, _ in diff[e]):2d}/{len(diff[e])}  {median(abs(ms) for _, ms in diff[e]):4.0f} ms  {median(d for d, _ in diff[e]):+4.1f}")
