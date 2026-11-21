#!/usr/bin/env python3
"""Proposes the 8 event times on saved swing clips with SwingNet, for a person to accept or correct.

SwingNet and its weights are from github.com/wmcnally/golfdb (McNally et al., CVPR Workshops 2019), CC BY-NC 4.0.
They're used for review proposals only and don't ship in the app. Proposals aren't ground truth.

  data/swingnet/venv/bin/python -I tools/swingnet_propose.py <session> <label> [--limit N]

Reads data/sessions/<session>/<label>/{result.json,landmarks.csv,clips/}, writes swingnet.json beside them.
"""
import argparse
import bisect
import csv
import importlib.util
import json
from pathlib import Path

import cv2
import numpy as np
import torch
from torch import nn

ROOT = Path(__file__).resolve().parent.parent
DL = ROOT / "data/swingnet/dl"
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
SIZE = 160
MEAN, STD = np.array([0.485, 0.456, 0.406]), np.array([0.229, 0.224, 0.225])
CROP_TORSOS = 5.5  # golfer plus the club above the head; GolfDB's clips frame the golfer about this tightly


def load_model(device, tuned=None):
    spec = importlib.util.spec_from_file_location("MobileNetV2", DL / "golfdb/MobileNetV2.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    class EventDetector(nn.Module):  # the repo's model, without its CUDA calls and unused MobileNet download
        def __init__(self):
            super().__init__()
            self.cnn = nn.Sequential(*list(module.MobileNetV2(width_mult=1.0).children())[0][:19])
            self.rnn = nn.LSTM(1280, 256, 1, batch_first=True, bidirectional=True)
            self.lin = nn.Linear(512, 9)

        def forward(self, x):
            n, t, c, h, w = x.size()
            features = self.cnn(x.view(n * t, c, h, w)).mean(3).mean(2)
            out, _ = self.rnn(features.view(n, t, -1))
            return self.lin(out).view(n * t, 9)

    model = EventDetector()
    saved = torch.load(DL / "swingnet_1800.pth.tar", map_location="cpu", weights_only=True)
    model.load_state_dict(saved["model_state_dict"])
    if tuned:  # LSTM and output layer retrained by tools/swingnet_finetune.py; image layers stay SwingNet's
        ft = torch.load(tuned, map_location="cpu", weights_only=True)
        model.rnn.load_state_dict(ft["rnn"])
        model.lin.load_state_dict(ft["lin"])
    return model.to(device).eval()


def read_pose(path):
    """(time ms, hips x, hips y, torso length) for each frame with a body."""
    rows = []
    with open(path) as f:
        for r in csv.reader(line for line in f if not line.startswith("#")):
            if r[0] == "t_ms" or "" in r:
                continue
            x = [float(v) for v in r]
            sx, sy, hx, hy = (x[5] + x[7]) / 2, (x[6] + x[8]) / 2, (x[9] + x[11]) / 2, (x[10] + x[12]) / 2
            torso = ((sx - hx) ** 2 + (sy - hy) ** 2) ** 0.5
            if torso > 0:
                rows.append((x[0], hx, hy, torso))
    return rows


def golfer_box(pose, times, start, end, scale):
    """Square around the golfer, from the median pose during the swing. None when pose has nothing there."""
    window = pose[bisect.bisect_left(times, start):bisect.bisect_right(times, end)]
    if not window:
        return None
    hx, hy, torso = (float(np.median([p[i] for p in window])) * scale for i in (1, 2, 3))
    side = CROP_TORSOS * torso
    return hx - side / 2, hy - 0.6 * side, side


def read_frames(clip, box):
    cap = cv2.VideoCapture(str(clip))
    fps = cap.get(cv2.CAP_PROP_FPS)
    frames = []
    while True:
        ok, img = cap.read()
        if not ok:
            break
        if box:
            left, top, side = box
            # Grey padding where the square leaves the picture, as the repo pads its frames.
            M = np.float32([[SIZE / side, 0, -left * SIZE / side], [0, SIZE / side, -top * SIZE / side]])
            img = cv2.warpAffine(img, M, (SIZE, SIZE), flags=cv2.INTER_AREA, borderValue=(0.406 * 255, 0.456 * 255, 0.485 * 255))
        else:
            img = cv2.resize(img, (SIZE, SIZE))
        frames.append(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
    cap.release()
    return np.asarray(frames), fps


def propose(model, frames, device):
    tensor = torch.from_numpy((frames / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
    parts = []
    with torch.no_grad():
        for i in range(0, len(tensor), 64):
            logits = model(tensor[i:i + 64].unsqueeze(0).to(device))
            parts.append(torch.softmax(logits, dim=1).cpu().numpy())
    probs = np.concatenate(parts)
    free = probs[:, :8].argmax(axis=0)
    best = ordered_frames(probs[:, :8])
    return best, probs[best, range(8)], bool(np.all(free[:-1] <= free[1:]))


def ordered_frames(probs):
    """The most likely frames for the 8 events given that they happen in order. Picking each alone can put them out of order."""
    logp = np.log(probs + 1e-9)
    frames, events = logp.shape
    score = logp[:, 0].copy()
    back = np.zeros((frames, events), dtype=int)
    for e in range(1, events):
        best_so_far = np.maximum.accumulate(score)
        back[:, e] = [int(np.argmax(score[:i + 1])) for i in range(frames)]
        score = best_so_far + logp[:, e]
    path = [int(np.argmax(score))]
    for e in range(events - 1, 0, -1):
        path.append(int(back[path[-1], e]))
    return np.array(path[::-1])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("session")
    parser.add_argument("label")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--v6", action="store_true", help="hybrid + timing prior (needs data/swingnet/swingnet_ft.pth); output goes to swingnet_v6.json")
    parser.add_argument("--model", help="fine-tuned weights (data/swingnet/swingnet_ft.pth); output goes to swingnet_ft.json")
    a = parser.parse_args()
    folder = ROOT / "data/sessions" / a.session / a.label
    result = json.loads((folder / "result.json").read_text())
    pose = read_pose(folder / "landmarks.csv")
    times = [p[0] for p in pose]
    full = cv2.VideoCapture(str(ROOT / "data/sessions" / a.session / "video.mp4"))
    full_width = full.get(cv2.CAP_PROP_FRAME_WIDTH)
    full.release()
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = load_model(device, a.model)
    tuned = load_model(device, ROOT / "data/swingnet/swingnet_ft.pth") if a.v6 else None
    out = []
    swings = [s for s in result["swings"] if s.get("clip")][:a.limit]
    for s in swings:
        clip = folder / s["clip"]
        cap = cv2.VideoCapture(str(clip))
        scale = cap.get(cv2.CAP_PROP_FRAME_WIDTH) / full_width
        cap.release()
        box = golfer_box(pose, times, s["start_ms"], s["end_ms"], scale)
        frames, fps = read_frames(clip, box)
        best, conf, free_in_order = propose_v6(model, tuned, frames, fps, device) if a.v6 else propose(model, frames, device)
        out.append({
            "swing_id": s["swing_id"],
            "fps": fps,
            "cropped": box is not None,
            "events_ms": {e: round(s["start_ms"] + int(f) / fps * 1000) for e, f in zip(EVENTS, best)},
            "confidence": {e: round(float(c), 3) for e, c in zip(EVENTS, conf)},
            "in_order": free_in_order,  # False: SwingNet's own picks were out of order, so this clip is less trustworthy
        })
    name, source = ("swingnet_v6.json", "SwingNet + fine-tuned LSTM (hybrid) with a timing prior on address and finish, CC BY-NC 4.0") if a.v6 else ("swingnet_ft.json", f"SwingNet fine-tuned ({a.model}), CC BY-NC 4.0") if a.model else ("swingnet.json", "SwingNet, CC BY-NC 4.0")
    (folder / name).write_text(json.dumps({"source": source + "; proposals, not ground truth", "swings": out}, indent=1))
    print(f"{a.session}/{a.label}: {len(out)} clips, {sum(o['in_order'] for o in out)} with events in order")


# v6 (third round, 13 Nov): hybrid probabilities (tuned model for address, toe-up, mid-backswing; SwingNet for the rest),
# then address and finish re-picked with a timing prior: weight, typical gap (ms) and spread (ms) from the neighbouring event.
# Fitted on the owner's blind marks plus the events moved in review; see docs/archive/OVERNIGHT_PROGRESS.md (third round).
# Address only. The finish prior (weight 8, 480 ms, 128 ms) made finish a near-fixed offset (412/489 clips within 1 frame of
# mid-follow-through + 480 ms), its weight was unstable across folds (0.25-4), and the finish target itself is open
# (owner marked start of hold; the spec says "just before the golfer relaxes"). Leaving finish out was decided after seeing results.
# 14 Nov: finish restored with its 13 Nov numbers unchanged, after a held-out test on 56 new blind swings marked at the end of the hold:
# finish within 2 frames 7 -> 25 of 56, median 167 -> 50 ms (closer 40, tie 8, worse 8). It still acts close to a fixed
# mid-follow-through + 480 ms (that rule alone gets 22/56). See results/swingnet_ft/held_out_summary.md.
HELD_PRIOR = {0: (4, 490, 104),  # address: weight, gap before toe-up (ms), spread (ms); fitted on all labels (folds chose 8 in 6 of 7, 2 in 1)
              7: (8, 480, 128)}  # finish: weight, gap after mid-follow-through (ms), spread (ms)


def held_prior(probs, best, fps, prior=None):
    best = best.copy()
    for e, (lam, mu, sd) in (prior or HELD_PRIOR).items():
        lo, hi = (0, best[1] - 1) if e == 0 else (best[6] + 1, len(probs) - 1)
        if hi < lo:
            continue
        f = np.arange(lo, hi + 1)
        gap = (best[1] - f if e == 0 else f - best[6]) * 1000 / fps
        best[e] = lo + int(np.argmax(np.log(probs[lo:hi + 1, e] + 1e-4) - lam * 0.5 * ((gap - mu) / sd) ** 2))
    return best


def both_probs(base, tuned, frames, device):
    """SwingNet's and the tuned model's per-frame probabilities. They share SwingNet's image layers, so the CNN runs once per 64-frame chunk."""
    tensor = torch.from_numpy((frames / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
    pb, pt = [], []
    with torch.no_grad():
        for i in range(0, len(tensor), 64):
            feats = base.cnn(tensor[i:i + 64].to(device)).mean(3).mean(2)[None]
            for m, out in ((base, pb), (tuned, pt)):
                out.append(torch.softmax(m.lin(m.rnn(feats)[0])[0], dim=1).cpu().numpy())
    return np.concatenate(pb), np.concatenate(pt)


def propose_v6(base, tuned, frames, fps, device):
    probs, pt = both_probs(base, tuned, frames, device)
    probs[:, :3] = pt[:, :3]
    free = probs[:, :8].argmax(axis=0)
    best = held_prior(probs, ordered_frames(probs[:, :8]), fps)
    return best, probs[best, range(8)], bool(np.all(free[:-1] <= free[1:]))


def self_test():
    probs = np.full((10, 8), 0.01)
    for e, f in enumerate([0, 1, 2, 4, 5, 6, 7, 9]):
        probs[f, e] = 0.5
    assert list(ordered_frames(probs)) == [0, 1, 2, 4, 5, 6, 7, 9]
    probs[8, 2] = 0.9  # a confident mid-backswing after impact, as seen on lefty16 swing 7
    path = ordered_frames(probs)
    assert all(path[i] <= path[i + 1] for i in range(7)), path
    assert path[5] == 6 and path[2] == 2, path
    # timing prior: two equal finish peaks, the one ~480 ms after mid-follow-through wins (30 fps: 14 frames, not 30)
    p = np.full((60, 9), 0.01)
    p[40, 7] = p[56, 7] = 0.5
    b = np.array([5, 15, 18, 20, 22, 24, 26, 56])
    p[3, 0] = p[0, 0] = 0.5  # address: two equal peaks, the one ~490 ms before toe-up (frame 15) wins
    assert held_prior(p, b, 30.0)[0] == 0, held_prior(p, b, 30.0)
    assert held_prior(p, b, 30.0)[7] == 40, held_prior(p, b, 30.0)  # 14 frames after mid-follow-through (26), not 30


if __name__ == "__main__":
    self_test()
    main()
