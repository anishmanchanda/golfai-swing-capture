#!/usr/bin/env python3
"""Experiment: place address and finish from stillness in the clip's own video frames, instead of v6's timing prior.

  data/swingnet/venv/bin/python -I tools/motion_events.py dump    # per-frame motion of each blind-marked clip (light, Mac)
  data/swingnet/venv/bin/python -I tools/motion_events.py score   # choose on the 18 old blind swings, test on the 56 newer

Motion is the mean absolute change between consecutive 160x160 grey crops (the crop SwingNet sees), smoothed over 3
frames and divided by the clip's own still level (its 10th percentile), so 1 means "as still as this clip gets".
Probabilities are the cached ones (data/swingnet/probs.npz from leave-one-video-out models, probs_new.npz).
Scored against the owner's blind marks only. Results: results/swingnet_ft/motion_events.md.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import EVENTS, ROOT, held_prior, ordered_frames  # noqa: E402

SETS = {"old": ("labels/review/blind/blind_marks.json", "data/swingnet/probs.npz"),
        "new": ("labels/review/blind_new/blind_marks.json", "data/swingnet/probs_new.npz")}
CACHE = ROOT / "data/swingnet/motion.npz"


def marks(name):
    return [m for m in json.loads((ROOT / SETS[name][0]).read_text())["swings"] if m["status"] == "accepted"]


def dump():
    import cv2
    from swingnet_propose import golfer_box, read_frames, read_pose
    out = {}
    for name in SETS:
        for v in sorted({m["video"] for m in marks(name)}):
            folder = ROOT / "data/sessions" / v / "ipad_v4"
            by_id = {s["swing_id"]: s for s in json.loads((folder / "result.json").read_text())["swings"]}
            pose = read_pose(folder / "landmarks.csv")
            times = [p[0] for p in pose]
            wf = folder / "full_width.txt"
            if wf.exists():
                full_width = float(wf.read_text())
            else:
                full = cv2.VideoCapture(str(ROOT / "data/sessions" / v / "video.mp4"))
                full_width = full.get(cv2.CAP_PROP_FRAME_WIDTH)
                full.release()
            for m in (m for m in marks(name) if m["video"] == v):
                s = by_id[m["swing_id"]]
                cap = cv2.VideoCapture(str(folder / s["clip"]))
                scale = cap.get(cv2.CAP_PROP_FRAME_WIDTH) / full_width
                cap.release()
                frames, fps = read_frames(folder / s["clip"], golfer_box(pose, times, s["start_ms"], s["end_ms"], scale))
                grey = frames.astype(np.float32).mean(axis=3)
                d = np.abs(grey[1:] - grey[:-1]).mean(axis=(1, 2))
                key = f"{v}_{m['swing_id']}"
                out[f"d_{key}"], out[f"meta_{key}"] = np.concatenate([[d[0]], d]), np.array([fps, s["start_ms"]])
                print(key, len(frames), flush=True)
    np.savez_compressed(CACHE, **out)


def still(d, fps):
    k = max(1, int(round(fps / 30 * 3)) | 1)  # about 3 frames at 30 fps, odd
    sm = np.convolve(np.pad(d, k // 2, mode="edge"), np.ones(k) / k, mode="valid")
    return sm / max(np.percentile(sm, 10), 1e-6)


def pick(m, best, thr, fps, how):
    """Address: the last still frame before toe-up. Finish: the first (start of the hold) or last (end) still frame of
    the first still stretch after mid-follow-through. Falls back to v6's pick when there is no such frame."""
    out = best.copy()
    a = [f for f in range(0, best[1]) if m[f] <= thr]
    if a:
        out[0] = a[-1]
    after = [f for f in range(best[6] + 1, len(m)) if m[f] <= thr]
    if after:
        start = end = after[0]
        while end + 1 < len(m) and m[end + 1] <= thr:
            end += 1
        out[7] = start if how == "start" else end
    return out


def table(rows, name):
    print(f"\n{name}: within 2 frames of the owner's mark / swings, median |error| ms, median signed ms (+ = late)")
    for meth in rows[0][1]:
        cells = []
        for e in (0, 7):
            f = np.array([abs(r[1][meth][e]) * r[0] / 1000 for r in rows])
            s = np.array([r[1][meth][e] for r in rows])
            cells.append(f"{EVENTS[e]} {int((f <= 2).sum()):2d}/{len(f)} {np.median(np.abs(s)):4.0f} {np.median(s):+5.0f}")
        print(f"  {meth:22s} " + " | ".join(cells))


def run(name, thrs):
    z, mo = np.load(ROOT / SETS[name][1]), np.load(CACHE)
    rows = []
    for mk in marks(name):
        key = f"{mk['video']}_{mk['swing_id']}"
        fps, start = mo[f"meta_{key}"]
        p = z[f"sn_{key}"].copy()
        p[:, :3] = z[f"ft_{key}"][:, :3]
        hb = ordered_frames(p[:, :8])
        v6 = held_prior(p, hb, fps)
        m = still(mo[f"d_{key}"][:len(p)], fps)
        picks = {"hybrid": hb, "v6 (prior)": v6}
        for thr in thrs:
            for how in ("start", "end"):
                picks[f"motion thr {thr} {how}"] = pick(m, v6, thr, fps, how)
        truth = [mk["events_ms"][e] or 0 for e in EVENTS]  # address and finish are always marked; others may be None
        rows.append((fps, {k: [start + b[e] * 1000 / fps - truth[e] for e in range(8)] for k, b in picks.items()}, mk["video"]))
    return rows


if __name__ == "__main__":
    if sys.argv[1] == "dump":
        dump()
    else:
        thrs = [float(x) for x in sys.argv[2:]] or [1.5, 2, 3, 4, 6]
        table(run("old", thrs), "OLD 18 blind swings (finish marked at the START of the hold)")
        new = run("new", thrs)
        table(new, "NEW 56 blind swings (finish marked at the END of the hold)")
        table([r for r in new if r[2] != "adam22"], "NEW without adam22 (backlit)")
