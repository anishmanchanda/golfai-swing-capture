#!/usr/bin/env python3
"""Experiment: sequence layers retrained on GolfDB's TRAINING clips (splits 2-4), scored once on its test clips (split 1).

Runs on Colab only (videos, GPU):
  python tools/golfdb_head.py extract windows.json feats/    # every GolfDB clip: SwingNet image features and motion
  python tools/golfdb_head.py train feats/ out.json          # train variants, choose on a validation fold, test once

extract saves, per clip, for GolfDB's own window and bbox crop ("gdb", all 1400 clips) and for the rule's clips
("full" and "low", test clips only, from tools/golfdb_v6.py windows): the 1280 image features per frame, SwingNet's
and our fine-tune's probabilities, and motion (mean absolute change between consecutive grey 160 px crops).
SwingNet's image layers were themselves trained on splits 2-4, so validation scores (a fold of splits 2-4, held out
by video) are optimistic; they are used only to choose between variants. The test clips are never used to choose.
SwingNet and GolfDB are CC BY-NC 4.0.
"""
import json
import os
import time
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SIZE = 160


def extract(windows, dst):
    import subprocess
    import cv2
    import pandas as pd
    import torch
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from swingnet_propose import MEAN, STD, load_model
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    base, tuned = load_model(dev), load_model(dev, ROOT / "data/swingnet/swingnet_ft.pth")
    grey = (0.406 * 255, 0.456 * 255, 0.485 * 255)
    df = pd.read_pickle(ROOT / "data/swingnet/dl/golfdb/data/golfDB.pkl")
    rule = json.loads(Path(windows).read_text())  # test clips: the rule's clips
    os.makedirs(dst, exist_ok=True)
    os.makedirs("videos", exist_ok=True)
    log = json.load(open(f"{dst}/videos.json")) if os.path.exists(f"{dst}/videos.json") else {}

    def gdb_crop(img, bbox):
        H, W = img.shape[:2]
        x, y, w, h = int(W * bbox[0]), int(H * bbox[1]), int(W * bbox[2]), int(H * bbox[3])
        crop = img[y:y + h, x:x + w]
        r = SIZE / max(crop.shape[:2])
        rs = cv2.resize(crop, (int(crop.shape[1] * r), int(crop.shape[0] * r)))
        dw, dh = SIZE - rs.shape[1], SIZE - rs.shape[0]
        return cv2.copyMakeBorder(rs, dh // 2, dh - dh // 2, dw // 2, dw - dw // 2, cv2.BORDER_CONSTANT, value=grey)

    def pose_crop(img, box):
        if box is None:
            return cv2.resize(img, (SIZE, SIZE))
        left, top, side = box
        M = np.float32([[SIZE / side, 0, -left * SIZE / side], [0, SIZE / side, -top * SIZE / side]])
        return cv2.warpAffine(img, M, (SIZE, SIZE), flags=cv2.INTER_AREA, borderValue=grey)

    def run(frames):
        f = np.asarray(frames)
        g = f.mean(axis=3, dtype=np.float32)
        d = np.abs(g[1:] - g[:-1]).mean(axis=(1, 2))
        feats, pb, pt = [], [], []
        with torch.no_grad():
            for k in range(0, len(f), 64):
                # Normalised 64 frames at a time: a whole long clip as float64 took over 3 GB on the 8 GB Mac.
                x = torch.from_numpy((f[k:k + 64] / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
                ft = base.cnn(x.to(dev)).mean(3).mean(2)
                feats.append(ft.cpu().numpy())
                for m, o in ((base, pb), (tuned, pt)):
                    o.append(torch.softmax(m.lin(m.rnn(ft[None])[0])[0], dim=1).cpu().numpy())
        return (np.concatenate(feats).astype(np.float16), np.concatenate(pb).astype(np.float16),
                np.concatenate(pt).astype(np.float16), np.concatenate([[d[0]], d]).astype(np.float32))

    # Test videos first, so a download block costs training clips, not test clips.
    done = 0
    pending = []  # downloads that failed; logged as failed only once a later one works
    for n, (yt, g) in enumerate(sorted(df.groupby("youtube_id"), key=lambda kv: (1 not in set(kv[1].split), kv[0]),
                                      reverse=bool(os.environ.get("REVERSE")))):  # REVERSE: a second machine works from the far end

        if yt in log:
            continue
        if len(pending) >= 5:
            print("BLOCKED", pending, flush=True)
            return
        local = bool(os.environ.get("LOCAL"))  # videos are uploaded into videos/ by another machine; never download
        if local and not os.path.exists(f"videos/{yt}.mp4"):
            continue
        if done >= int(os.environ.get("MAXV", "100000")):  # short passes: memory grew to 3.2 GB over one long pass on an 8 GB Mac
            print("PASS_LIMIT", flush=True)
            return
        done += 1
        if os.path.exists("STOP") and not local:  # stop file, so nothing has to be killed by name
            print("STOPPED", flush=True)
            return
        time.sleep(float(os.environ.get("PAUSE", "0")))
        path = f"videos/{yt}.mp4"
        for _ in range(0 if local else 3):
            try:
                subprocess.run(["yt-dlp", "-q", "--no-warnings", "-f",
                                "bv*[fps<=31][height<=720][ext=mp4]/b[fps<=31][height<=720]/bv*[fps<=31]",
                                "--remux-video", "mp4", "-o", path, f"https://www.youtube.com/watch?v={yt}"], timeout=600)
            except subprocess.TimeoutExpired:
                pass
            if os.path.exists(path):
                break
        if not os.path.exists(path):
            pending.append(yt)
            print(n + 1, yt, "download failed", flush=True)
            continue
        for y in pending:
            log[y] = dict(ok=False, why="download failed")
        pending = []
        if True:
            cap = cv2.VideoCapture(path)
            fps = cap.get(cv2.CAP_PROP_FPS)
            if fps > 31 or fps < 20:
                log[yt] = dict(ok=False, why=f"fps {fps:.2f}", ids=[int(i) for i in g.id])
            else:
                jobs = []
                for r in g.itertuples():
                    ev = [int(e) for e in r.events]
                    jobs.append((int(r.id), "gdb", ev[0], ev[-1], lambda img, b=[float(v) for v in r.bbox]: gdb_crop(img, b)))
                    w = rule.get(str(int(r.id)))
                    for mode in ("full", "low"):
                        if w and w[mode]:
                            jobs.append((int(r.id), mode, w[mode]["first"], w[mode]["last"], lambda img, b=w[mode]["box"]: pose_crop(img, b)))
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
                for r in g.itertuples():
                    i, ev = int(r.id), [int(e) for e in r.events]
                    out = dict(events=np.array(ev), fps=np.array(fps), slow=np.array(int(r.slow)), split=np.array(int(r.split)))
                    for i2, name, lo, hi, _ in jobs:
                        if i2 == i and len(frames[(i, name)]) > 8:
                            out[f"{name}_f"], out[f"{name}_b"], out[f"{name}_t"], out[f"{name}_d"] = run(frames[(i, name)])
                            out[f"{name}_first"] = np.array(lo)
                    np.savez(f"{dst}/{i}.npz", **out)
                log[yt] = dict(ok=True, fps=fps, frames=count, ids=[int(i) for i in g.id])
            cap.release()
            os.remove(path)
        json.dump(log, open(f"{dst}/videos.json", "w"))
        print(n + 1, yt, log[yt]["ok"], flush=True)
    print("DONE", sum(v["ok"] for v in log.values()), "of", len(log), flush=True)


if __name__ == "__main__":
    if sys.argv[1] == "extract":
        extract(sys.argv[2], sys.argv[3])
    else:
        from golfdb_head_train import main
        main(sys.argv[2], sys.argv[3])
