#!/usr/bin/env python3
"""Scores SwingNet, the hybrid and v6 against the owner's blind marks on the 4 held-out videos (14 Nov).

  data/swingnet/venv/bin/python -I tools/score_blind_new.py

Runs both models once per marked clip (light: one clip at a time on the Mac) and caches the probabilities in
data/swingnet/probs_new.npz, then decodes and scores. Nothing was fitted on these videos: v6's prior is the one
fitted on the 7 old videos, so this is a held-out test.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import EVENTS, ROOT, held_prior, ordered_frames  # noqa: E402

MARKS = ROOT / "labels/review/blind_new/blind_marks.json"
CACHE = ROOT / "data/swingnet/probs_new.npz"


def dump(swings):
    import cv2
    from swingnet_propose import both_probs, golfer_box, load_model, read_frames, read_pose
    import torch
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    base, tuned = load_model(device), load_model(device, ROOT / "data/swingnet/swingnet_ft.pth")
    out = {}
    for v in sorted({s["video"] for s in swings}):
        folder = ROOT / "data/sessions" / v / "ipad_v4"
        by_id = {s["swing_id"]: s for s in json.loads((folder / "result.json").read_text())["swings"]}
        pose = read_pose(folder / "landmarks.csv")
        times = [p[0] for p in pose]
        full = cv2.VideoCapture(str(ROOT / "data/sessions" / v / "video.mp4"))
        full_width = full.get(cv2.CAP_PROP_FRAME_WIDTH)
        full.release()
        for m in (m for m in swings if m["video"] == v):
            s = by_id[m["swing_id"]]
            cap = cv2.VideoCapture(str(folder / s["clip"]))
            scale = cap.get(cv2.CAP_PROP_FRAME_WIDTH) / full_width
            cap.release()
            frames, fps = read_frames(folder / s["clip"], golfer_box(pose, times, s["start_ms"], s["end_ms"], scale))
            sn, ft = both_probs(base, tuned, frames, device)
            key = f"{v}_{m['swing_id']}"
            out[f"sn_{key}"], out[f"ft_{key}"], out[f"meta_{key}"] = sn, ft, np.array([fps, s["start_ms"]])
            print(key, len(frames), flush=True)
    np.savez_compressed(CACHE, **out)


def picks(z, key):
    sn, ft = z[f"sn_{key}"], z[f"ft_{key}"]
    fps, start = z[f"meta_{key}"]
    hy = sn.copy()
    hy[:, :3] = ft[:, :3]
    hb = ordered_frames(hy[:, :8])
    v6 = held_prior(hy, hb, fps)
    # v6+fin: the finish prior dropped on 13 Nov (weight 8, 480 ms, 128 ms), numbers fixed before these videos were marked
    return fps, start, {"swingnet": ordered_frames(sn[:, :8]), "hybrid": hb, "v6": v6, "v6+fin": held_prior(hy, v6, fps, {7: (8, 480, 128)})}


def main():
    marks = json.loads(MARKS.read_text())["swings"]
    acc = [m for m in marks if m["status"] == "accepted"]
    print(f"{len(marks)} clips marked: {len(acc)} accepted, {sum(m['status'] == 'pending' for m in marks)} unreadable (U), "
          f"{sum(m['status'] == 'no_swing' for m in marks)} not a swing (X)\n")
    if not CACHE.exists():
        dump(acc)
    z = np.load(CACHE)
    errs = {}  # (method, video, swing, event) -> (frames, ms)
    for m in acc:
        key = f"{m['video']}_{m['swing_id']}"
        fps, start, p = picks(z, key)
        for meth, best in p.items():
            for e, name in enumerate(EVENTS):
                if m["events_ms"].get(name) is not None:
                    ms = start + best[e] * 1000 / fps - m["events_ms"][name]
                    errs[(meth, m["video"], m["swing_id"], name)] = (abs(ms) * fps / 1000, ms)
    groups = [("all 4 videos", None), ("without adam22 (backlit)", "adam22"), ("adam22 only", "!adam22")]
    for title, skip in groups:
        print(f"== {title} ==  within 2 frames / count, median |error| ms, median signed ms (+ = proposal later)")
        for name in EVENTS:
            row = []
            for meth in ("swingnet", "hybrid", "v6", "v6+fin"):
                xs = [x for k, x in errs.items() if k[0] == meth and k[3] == name and
                      (skip is None or (k[1] != skip if not skip.startswith("!") else k[1] == skip[1:]))]
                if xs:
                    f = np.array([x[0] for x in xs])
                    s = np.array([x[1] for x in xs])
                    row.append(f"{meth} {int((f <= 2).sum()):2d}/{len(f)} {np.median(np.abs(s)):4.0f} {np.median(s):+5.0f}")
            print(f"  {name:19s} " + " | ".join(row))
        print()
    for meth in ("hybrid", "v6"):
        base = {k[1:]: x[0] for k, x in errs.items() if k[0] == "swingnet"}
        own = {k[1:]: x[0] for k, x in errs.items() if k[0] == meth}
        d = [int(np.sign(base[k] - own[k])) for k in own if k[2] in ("address", "toe_up", "mid_backswing")]
        print(f"{meth} vs SwingNet on address/toe-up/mid-backswing: closer {d.count(1)}, tie {d.count(0)}, worse {d.count(-1)}")
    hy = {k[1:]: x[0] for k, x in errs.items() if k[0] == "hybrid" and k[3] == "address"}
    v6 = {k[1:]: x[0] for k, x in errs.items() if k[0] == "v6" and k[3] == "address"}
    d = [int(np.sign(hy[k] - v6[k])) for k in v6]
    print(f"v6 vs hybrid on address: closer {d.count(1)}, tie {d.count(0)}, worse {d.count(-1)}")
    a = {k[1:]: x[0] for k, x in errs.items() if k[0] == "v6" and k[3] == "finish"}
    b = {k[1:]: x[0] for k, x in errs.items() if k[0] == "v6+fin" and k[3] == "finish"}
    d = [int(np.sign(a[k] - b[k])) for k in b]
    print(f"v6+fin vs v6 on finish: closer {d.count(1)}, tie {d.count(0)}, worse {d.count(-1)}")
    g = [m["events_ms"]["finish"] - m["events_ms"]["mid_follow_through"] for m in acc]
    print(f"owner's finish minus mid-follow-through: median {np.median(g):.0f} ms, middle half {np.percentile(g, 25):.0f}-{np.percentile(g, 75):.0f} ms")


if __name__ == "__main__":
    main()
