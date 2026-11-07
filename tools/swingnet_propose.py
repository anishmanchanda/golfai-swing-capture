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


def load_model(device):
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
    best = probs[:, :8].argmax(axis=0)
    return best, probs[best, range(8)]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("session")
    parser.add_argument("label")
    parser.add_argument("--limit", type=int)
    a = parser.parse_args()
    folder = ROOT / "data/sessions" / a.session / a.label
    result = json.loads((folder / "result.json").read_text())
    pose = read_pose(folder / "landmarks.csv")
    times = [p[0] for p in pose]
    full = cv2.VideoCapture(str(ROOT / "data/sessions" / a.session / "video.mp4"))
    full_width = full.get(cv2.CAP_PROP_FRAME_WIDTH)
    full.release()
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = load_model(device)
    out = []
    swings = [s for s in result["swings"] if s.get("clip")][:a.limit]
    for s in swings:
        clip = folder / s["clip"]
        cap = cv2.VideoCapture(str(clip))
        scale = cap.get(cv2.CAP_PROP_FRAME_WIDTH) / full_width
        cap.release()
        box = golfer_box(pose, times, s["start_ms"], s["end_ms"], scale)
        frames, fps = read_frames(clip, box)
        best, conf = propose(model, frames, device)
        out.append({
            "swing_id": s["swing_id"],
            "fps": fps,
            "cropped": box is not None,
            "events_ms": {e: round(s["start_ms"] + int(f) / fps * 1000) for e, f in zip(EVENTS, best)},
            "confidence": {e: round(float(c), 3) for e, c in zip(EVENTS, conf)},
            "in_order": bool(all(best[i] <= best[i + 1] for i in range(7))),
        })
    (folder / "swingnet.json").write_text(json.dumps({"source": "SwingNet, CC BY-NC 4.0; proposals, not ground truth", "swings": out}, indent=1))
    print(f"{a.session}/{a.label}: {len(out)} clips, {sum(o['in_order'] for o in out)} with events in order")


if __name__ == "__main__":
    main()
