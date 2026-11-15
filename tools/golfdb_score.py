#!/usr/bin/env python3
"""GolfDB test split (P5), the Mac half: run the shipped swing rule on Colab's pose and score it GolfDB's way.

  python3 tools/golfdb_score.py <colab out dir> <work dir>   -> prints the tables for results/golfdb/README.md

Each clip's landmarks.csv goes through the Swift replay (the app's own rule and event offsets) twice: with pose
on every frame, and thinned to 15 pose fps (a mid-range phone; the iPad Air 4 ran about 30 during swings) and to 8 (about the vivo V2040, 6.2 to 8.4). The swing scored
is the detection that overlaps GolfDB's labelled window most, decided without looking at the event labels;
a clip with no overlapping detection scores 0 of 8. Scoring copies util.correct_preds: an event is right
if it is within max(round((impact - address) / 30), 1) frames of the label. Frames count from 1, as in
GolfDB's preprocess_videos.py, and pose rows were written at t = (count - 1) * 1000 / fps.
"""
import json
import statistics as st
import subprocess
import sys
from collections import Counter
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "ios/.build/release/replay"
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]


def thin(src, dst, step_ms):
    keep, nxt = [], None
    for line in src.read_text().splitlines():
        if line.startswith("#") or line.startswith("t_ms"):
            keep.append(line)
            continue
        t = int(line.split(",", 1)[0])
        if nxt is None or t >= nxt:
            keep.append(line)
            nxt = t + step_ms
    dst.write_text("\n".join(keep) + "\n")


def run(csv, work):
    work.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(REPLAY), str(csv), str(work / "result.json")], check=True, capture_output=True)
    return json.loads((work / "swings.json").read_text())


def score(manifest, ev, fps):
    """GolfDB's correct_preds on one clip; ev is GolfDB's 10 numbers (start, 8 events, end)."""
    lo, hi = (ev[0] - 1) * 1000 / fps, (ev[-1] - 1) * 1000 / fps
    best, overlap = None, 0.0
    for s in manifest["swings"]:
        o = min(hi, s["end_ms"]) - max(lo, s["start_ms"])
        if o > overlap:
            best, overlap = s, o
    tol = max(round((ev[6] - ev[1]) / 30), 1)
    if best is None:
        return dict(found=False, correct=[0] * 8, err_ms=[None] * 8, tol=tol, view=None)
    correct, err = [], []
    for k, name in enumerate(EVENTS):
        t = best["events"][name]["t_ms"]
        if t is None:
            correct.append(0)
            err.append(None)
            continue
        count = round(t * fps / 1000) + 1
        correct.append(int(abs(count - ev[1 + k]) <= tol))
        err.append(t - (ev[1 + k] - 1) * 1000 / fps)
    return dict(found=True, correct=correct, err_ms=err, tol=tol, view=best["camera_view"])


def table(rows, label):
    if not rows:
        return
    pce = 100 * st.mean(st.mean(r["correct"]) for r in rows)
    per = [100 * st.mean(r["correct"][k] for r in rows) for k in range(8)]
    print(f"| {label} | {len(rows)} | {sum(r['found'] for r in rows)} | {pce:.1f}% | "
          + " | ".join(f"{p:.0f}" for p in per) + " |")


def main(out, work):
    df = pd.read_pickle(ROOT / "data/swingnet/dl/golfdb/data/golfDB.pkl").set_index("id")
    videos = json.loads((out / "videos.json").read_text())
    sn = json.loads((out / "swingnet.json").read_text())
    fps_of = {i: v["fps"] for v in videos.values() if v["ok"] for i in v["ids"]}
    missing = [i for v in videos.values() if not v["ok"] for i in v["ids"]]
    res = {}
    for i, fps in sorted(fps_of.items()):
        csv = out / f"{i}.landmarks.csv"
        ev = [int(e) for e in df.loc[i, "events"]]
        full = run(csv, work / f"{i}/full")
        thin(csv, work / f"{i}.8fps.csv", 125)
        low = run(work / f"{i}.8fps.csv", work / f"{i}/8fps")
        thin(csv, work / f"{i}.15fps.csv", 66)
        mid = run(work / f"{i}.15fps.csv", work / f"{i}/15fps")
        res[i] = dict(slow=int(df.loc[i, "slow"]), view=str(df.loc[i, "view"]), full=score(full, ev, fps),
                      mid=score(mid, ev, fps), low=score(low, ev, fps), sn=sn.get(str(i)))
    (work / "scores.json").write_text(json.dumps(res, indent=1))
    print(f"downloaded: {len(fps_of)} clips from {sum(v['ok'] for v in videos.values())} videos; "
          f"missing: {len(missing)} clips from {sum(not v['ok'] for v in videos.values())} videos\n")
    print("| Clips | n | Swing found | PCE | " + " | ".join(EVENTS) + " |\n|---|---|---|---|" + "---|" * 8)
    for slow, name in ((0, "real-time"), (1, "slow motion")):
        rows = [r for r in res.values() if r["slow"] == slow]
        table([r["full"] for r in rows], f"Rule, every frame, {name}")
        table([r["mid"] for r in rows], f"Rule, 15 pose fps, {name}")
        table([r["low"] for r in rows], f"Rule, 8 pose fps, {name}")
        table([dict(found=True, **r["sn"]) for r in rows if r["sn"]], f"SwingNet, {name}")
    table([dict(found=True, **r["sn"]) for r in res.values() if r["sn"]], "SwingNet, all downloaded")
    for mode in ("full", "mid", "low"):
        rt = [r[mode] for r in res.values() if r["slow"] == 0 and r[mode]["found"]]
        med = {e: round(st.median(v)) if (v := [abs(r["err_ms"][k]) for r in rt if r["err_ms"][k] is not None]) else None
               for k, e in enumerate(EVENTS)}
        print(f"\nMedian |error| ms, rule {mode}, real-time, swings found ({len(rt)}): {med}")
        sign = {e: round(st.median(v)) if (v := [r["err_ms"][k] for r in rt if r["err_ms"][k] is not None]) else None
                for k, e in enumerate(EVENTS)}
        print(f"Median signed error ms (+ = late): {sign}")
    print("\nView, rule at 8 pose fps, real-time, swings found (GolfDB label, ours): ",
          dict(Counter((r["view"], r["low"]["view"]) for r in res.values() if r["slow"] == 0 and r["low"]["found"])))


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
