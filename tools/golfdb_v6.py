#!/usr/bin/env python3
"""GolfDB test split: the events-v6 SwingNet pipeline (tools/swingnet_propose.py --v6) scored GolfDB's way.

Three steps; the middle one runs on Colab (GPU, videos), the others on the Mac:

  python3 tools/golfdb_v6.py windows <colab out dir> <replay work dir> windows.json   # Mac: the rule's clips
  python tools/golfdb_v6.py colab windows.json probs/                                # Colab: per-frame probabilities
  data/swingnet/venv/bin/python -I tools/golfdb_v6.py score probs/ [scores.json]     # Mac: decode and score

Each clip gets SwingNet's and the fine-tuned model's per-frame probabilities on three windows:
  gdb   GolfDB's own labelled window and bbox crop, as in GolfDB's eval.py (checks we match SwingNet's 72.4%)
  full  the clip the rule cut with pose on every frame, cropped around the golfer from pose, as on the Mac
  low   the same with pose thinned to 8 fps, about the vivo; this is what the phone would hand SwingNet
The windows step uses the replay output of tools/golfdb_score.py (detections don't depend on event labels).
Frames count from 1, as in GolfDB's preprocess_videos.py; pose rows are at t = (count - 1) * 1000 / fps.
SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb); the fine-tune was trained on our 7 range videos only.
"""
import json
import os
import statistics as st
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
CROP_TORSOS = 5.5  # as swingnet_propose.golfer_box


def best_swing(manifest, ev, fps):
    """The detection overlapping GolfDB's window most, as golfdb_score.score picks it."""
    lo, hi = (ev[0] - 1) * 1000 / fps, (ev[-1] - 1) * 1000 / fps
    best, overlap = None, 0.0
    for s in manifest["swings"]:
        o = min(hi, s["end_ms"]) - max(lo, s["start_ms"])
        if o > overlap:
            best, overlap = s, o
    return best


def golfer_box(csv, start, end):
    """swingnet_propose.golfer_box on full-frame pose: median hips and torso during the swing."""
    hx, hy, tl = [], [], []
    for line in open(csv):
        if not line[0].isdigit():
            continue
        r = line.strip().split(",")
        if "" in r or not start <= int(r[0]) <= end:
            continue
        x = [float(v) for v in r]
        sx, sy, px, py = (x[5] + x[7]) / 2, (x[6] + x[8]) / 2, (x[9] + x[11]) / 2, (x[10] + x[12]) / 2
        t = ((sx - px) ** 2 + (sy - py) ** 2) ** 0.5
        if t > 0:
            hx.append(px), hy.append(py), tl.append(t)
    if not tl:
        return None
    side = CROP_TORSOS * st.median(tl)
    return [st.median(hx) - side / 2, st.median(hy) - 0.6 * side, side]


def windows(out, work, dst):
    import pandas as pd
    df = pd.read_pickle(ROOT / "data/swingnet/dl/golfdb/data/golfDB.pkl").set_index("id")
    videos = json.loads((out / "videos.json").read_text())
    res = {}
    for yt, v in videos.items():
        for i in v["ids"]:
            ev, fps = [int(e) for e in df.loc[i, "events"]], v["fps"]
            w = dict(youtube_id=yt, fps=fps, events=ev, bbox=[float(b) for b in df.loc[i, "bbox"]], slow=int(df.loc[i, "slow"]))
            for mode, sub in (("full", "full"), ("low", "8fps")):
                s = best_swing(json.loads((work / f"{i}/{sub}/swings.json").read_text()), ev, fps)
                w[mode] = None if s is None else dict(
                    first=round(s["start_ms"] * fps / 1000) + 1, last=round(s["end_ms"] * fps / 1000) + 1,
                    box=golfer_box(out / f"{i}.landmarks.csv", s["start_ms"], s["end_ms"]))
            res[str(i)] = w
    Path(dst).write_text(json.dumps(res))
    print(len(res), "clips;", sum(w["low"] is not None for w in res.values()), "with an 8 fps detection")


def colab(src, dst):
    """Needs beside this file: swingnet_propose.py, and ../data/swingnet/{swingnet_ft.pth, dl/swingnet_1800.pth.tar,
    dl/golfdb/MobileNetV2.py}, the layout swingnet_propose.load_model expects."""
    import subprocess
    import cv2
    import numpy as np
    import torch
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from swingnet_propose import MEAN, SIZE, STD, load_model
    base, tuned = load_model("cuda"), load_model("cuda", ROOT / "data/swingnet/swingnet_ft.pth")
    grey = (0.406 * 255, 0.456 * 255, 0.485 * 255)
    clips = json.loads(Path(src).read_text())
    os.makedirs(dst, exist_ok=True)
    os.makedirs("videos", exist_ok=True)
    by_video = {}
    for i, w in clips.items():
        by_video.setdefault(w["youtube_id"], []).append(i)

    def gdb_crop(img, bbox):  # GolfDB's preprocess_videos.py: bbox crop, longest side 160, grey letterbox
        H, W = img.shape[:2]
        x, y, w, h = int(W * bbox[0]), int(H * bbox[1]), int(W * bbox[2]), int(H * bbox[3])
        crop = img[y:y + h, x:x + w]
        r = SIZE / max(crop.shape[:2])
        rs = cv2.resize(crop, (int(crop.shape[1] * r), int(crop.shape[0] * r)))
        dw, dh = SIZE - rs.shape[1], SIZE - rs.shape[0]
        return cv2.copyMakeBorder(rs, dh // 2, dh - dh // 2, dw // 2, dw - dw // 2, cv2.BORDER_CONSTANT, value=grey)

    def pose_crop(img, box):  # swingnet_propose.read_frames
        if box is None:
            return cv2.resize(img, (SIZE, SIZE))
        left, top, side = box
        M = np.float32([[SIZE / side, 0, -left * SIZE / side], [0, SIZE / side, -top * SIZE / side]])
        return cv2.warpAffine(img, M, (SIZE, SIZE), flags=cv2.INTER_AREA, borderValue=grey)

    def probs(frames):  # swingnet_propose.both_probs: shared image layers, 64-frame chunks
        x = torch.from_numpy((np.asarray(frames) / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
        pb, pt = [], []
        with torch.no_grad():
            for k in range(0, len(x), 64):
                feats = base.cnn(x[k:k + 64].cuda()).mean(3).mean(2)[None]
                for m, o in ((base, pb), (tuned, pt)):
                    o.append(torch.softmax(m.lin(m.rnn(feats)[0])[0], dim=1).cpu().numpy())
        return np.concatenate(pb).astype(np.float16), np.concatenate(pt).astype(np.float16)

    for n, (yt, ids) in enumerate(sorted(by_video.items())):
        if all(os.path.exists(f"{dst}/{i}.npz") for i in ids):
            continue
        path = f"videos/{yt}.mp4"
        for _ in range(4):  # YouTube sometimes answers 403; a retry usually works
            subprocess.run(["yt-dlp", "-q", "--no-warnings", "-f",
                            "bv*[fps<=31][height<=720][ext=mp4]/b[fps<=31][height<=720]/bv*[fps<=31]",
                            "--remux-video", "mp4", "-o", path, f"https://www.youtube.com/watch?v={yt}"], timeout=600)
            if os.path.exists(path):
                break
        else:
            print("download failed", yt, flush=True)  # its clips get no .npz and are reported as missing by score
            continue
        cap = cv2.VideoCapture(path)
        fps = cap.get(cv2.CAP_PROP_FPS)
        jobs = []  # (clip id, window name, first, last, crop function)
        for i in ids:
            w = clips[i]
            if abs(fps - w["fps"]) > 0.05:
                print("fps mismatch", yt, fps, w["fps"], flush=True)
            jobs.append((i, "gdb", w["events"][0], w["events"][-1], lambda img, b=w["bbox"]: gdb_crop(img, b)))
            for mode in ("full", "low"):
                if w[mode]:
                    jobs.append((i, mode, w[mode]["first"], w[mode]["last"], lambda img, b=w[mode]["box"]: pose_crop(img, b)))
        frames = {(j[0], j[1]): [] for j in jobs}
        count, last = 0, max(j[3] for j in jobs)
        while count < last:
            ok, img = cap.read()
            if not ok:
                break
            count += 1
            for i, name, lo, hi, crop in jobs:
                if lo <= count <= hi:
                    frames[(i, name)].append(cv2.cvtColor(crop(img), cv2.COLOR_BGR2RGB))
        cap.release()
        os.remove(path)
        for i in ids:
            out = {}
            for i2, name, lo, hi, _ in jobs:
                if i2 == i and frames[(i, name)]:
                    out[f"{name}_b"], out[f"{name}_t"] = probs(frames[(i, name)])
                    out[f"{name}_first"] = np.array(lo)
            np.savez_compressed(f"{dst}/{i}.npz", **out)
        print(n + 1, yt, count, flush=True)
    print("DONE", flush=True)


def score(src, dst=None):
    import numpy as np
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from swingnet_propose import held_prior, ordered_frames
    clips = json.loads((Path(src) / "windows.json").read_text())

    def decode(pb, pt, how, fps):
        pb, pt = pb.astype(np.float64), pt.astype(np.float64)
        if how == "swingnet":  # GolfDB's correct_preds: each event's most likely frame on its own
            return pb[:, :8].argmax(axis=0)
        p = pb.copy()
        p[:, :3] = pt[:, :3]  # hybrid: tuned model for address, toe-up, mid-backswing
        return held_prior(p, ordered_frames(p[:, :8]), fps)  # v6

    res = {}
    for i, w in clips.items():
        f = Path(src) / f"{i}.npz"
        if not f.exists():
            continue
        z = np.load(f)
        ev, fps = w["events"], w["fps"]
        tol = max(round((ev[6] - ev[1]) / 30), 1)
        r = dict(slow=w["slow"], tol=tol)
        for win in ("gdb", "full", "low"):
            for how in ("swingnet", "v6"):
                if f"{win}_b" not in z:
                    r[f"{win}_{how}"] = dict(found=False, correct=[0] * 8, err_ms=[None] * 8)
                    continue
                pred = int(z[f"{win}_first"]) + decode(z[f"{win}_b"], z[f"{win}_t"], how, fps)
                r[f"{win}_{how}"] = dict(found=True, correct=[int(abs(int(p) - e) <= tol) for p, e in zip(pred, ev[1:9])],
                                         err_ms=[(int(p) - e) * 1000 / fps for p, e in zip(pred, ev[1:9])])
        res[i] = r
    if dst:
        Path(dst).write_text(json.dumps(res, indent=1))
    print(f"{len(res)} clips scored\n")
    print("| Clips | Window | Decoding | n | PCE | " + " | ".join(EVENTS) + " |\n|---|---|---|---|---|" + "---|" * 8)
    for slow, name in ((0, "real-time"), (1, "slow motion")):
        for win in ("gdb", "full", "low"):
            for how in ("swingnet", "v6"):
                rows = [r[f"{win}_{how}"] for r in res.values() if r["slow"] == slow]
                pce = 100 * st.mean(st.mean(x["correct"]) for x in rows)
                per = [100 * st.mean(x["correct"][k] for x in rows) for k in range(8)]
                print(f"| {name} | {win} | {how} | {len(rows)} | {pce:.1f}% | " + " | ".join(f"{p:.0f}" for p in per) + " |")
    print("\nMedian signed error ms, real-time, found (+ = late):")
    for win in ("gdb", "full", "low"):
        for how in ("swingnet", "v6"):
            rows = [r[f"{win}_{how}"] for r in res.values() if r["slow"] == 0 and r[f"{win}_{how}"]["found"]]
            print(f"  {win:4s} {how:8s}", {e: round(st.median(x["err_ms"][k] for x in rows)) for k, e in enumerate(EVENTS)})


if __name__ == "__main__":
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "windows":
        windows(Path(args[0]), Path(args[1]), args[2])
    elif cmd == "colab":
        colab(*args)
    else:
        score(*args)
