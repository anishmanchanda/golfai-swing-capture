#!/usr/bin/env python3
"""Derive all 8 events from the phone rule's own anchors (address, top, impact) by fixed distances.
For each event, the anchor and the distance (median, ms) are chosen on the owner's 18 old blind swings only; then scored once on the 56 new ones.
Measures a possible phone-side post-correction; changes nothing that ships.   python3 tools/rule_offsets.py"""
import json
import numpy as np

EV = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
ANCHORS = ["address", "top", "impact"]


def load(marks, blind):
    own = [m for m in json.load(open(marks))["swings"] if m["status"] == "accepted"]
    fps = {(s["video"], s["swing_id"]): s["fps"] for s in json.load(open(blind))["swings"]}
    out = []
    for m in own:
        run = {s["swing_id"]: s for s in json.load(open(f"data/sessions/{m['video']}/ipad_v4/result.json"))["swings"]}
        ev = run.get(m["swing_id"], {}).get("events_ms")
        if ev and all(a in ev for a in ANCHORS):
            out.append((m, ev, fps[(m["video"], m["swing_id"])]))
    return out


old, new = load("labels/review/blind/blind_marks.json", "data/blind/blind.json"), load("labels/review/blind_new/blind_marks.json", "data/blind_new/blind.json")
print(f"fit on {len(old)} old swings, test on {len(new)} new\n")
print(f"{'event':19s} anchor  distance(ms)  old IQR(ms) | NEW within 2 frames  median |err| ms | rule's own (if reported)")
for e in EV:
    best = None
    for a in ANCHORS:
        d = [m["events_ms"][e] - ev[a] for m, ev, f in old if m["events_ms"].get(e) is not None]
        if len(d) < 8:
            continue
        spread = np.percentile(d, 75) - np.percentile(d, 25)
        if best is None or spread < best[0]:
            best = (spread, a, float(np.median(d)))
    if best is None:
        print(f"{e:19s} not enough old marks")
        continue
    spread, a, off = best
    x = [(ev[a] + off - m["events_ms"][e], f) for m, ev, f in new if m["events_ms"].get(e) is not None]
    fr = np.array([abs(d) * f / 1000 for d, f in x])
    own = [(ev[e] - m["events_ms"][e], f) for m, ev, f in new if m["events_ms"].get(e) is not None and e in ev]
    ownfr = f"{int((np.round([abs(d) * f / 1000 for d, f in own]) <= 2).sum())}/{len(own)}" if own else "-"
    print(f"{e:19s} {a:7s} {off:+9.0f}     {spread:7.0f}     | {int((np.round(fr) <= 2).sum()):2d}/{len(x)}              {np.median([abs(d) for d, f in x]):6.0f}        | {ownfr}")
