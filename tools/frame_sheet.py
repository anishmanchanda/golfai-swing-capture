#!/usr/bin/env python3
"""Labelled frame sheets of one iPad clip, cropped to the golfer, for marking events by eye. Reads no marks or proposals.

  data/swingnet/venv/bin/python -I tools/frame_sheet.py <video> <swing_id> coarse [step]      every step-th frame of the clip
  data/swingnet/venv/bin/python -I tools/frame_sheet.py <video> <swing_id> fine f1 f2 ...     fine NAME f1 f2 ...: one row of 7 frames (f-3..f+3) per centre

Tiles show the clip frame number. Time = start_ms + frame * 1000 / fps. Writes data/sheets/<video>_<id>_<mode>.jpg.
"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import ROOT, golfer_box, read_pose  # noqa: E402

TILE = 170
BIG = 230  # fine sheets: 7 frames a row, big enough to see the shaft


def frames(video, swing_id, size=TILE):
    folder = ROOT / "data/sessions" / video / "ipad_v4"
    s = next(s for s in json.loads((folder / "result.json").read_text())["swings"] if s["swing_id"] == swing_id)
    pose = read_pose(folder / "landmarks.csv")
    box = golfer_box(pose, [p[0] for p in pose], s["start_ms"], s["end_ms"], 1.0)
    cap = cv2.VideoCapture(str(folder / s["clip"]))
    fps, out = cap.get(cv2.CAP_PROP_FPS), []
    while True:
        ok, img = cap.read()
        if not ok:
            break
        if box:
            left, top, side = box
            img = cv2.warpAffine(img, np.float32([[size / side, 0, -left * size / side], [0, size / side, -top * size / side]]), (size, size))
        else:
            img = cv2.resize(img, (size, size))
        out.append(img)
    return out, fps, s["start_ms"]


def tile(img, n):
    img = img.copy()
    cv2.putText(img, str(n), (3, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 0, 0), 3)
    cv2.putText(img, str(n), (3, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 255), 1)
    return img


def main():
    video, swing_id, mode = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    imgs, fps, start = frames(video, swing_id, TILE if mode == "coarse" else BIG)
    blank = np.zeros_like(imgs[0])
    if mode == "coarse":
        step = int(sys.argv[4]) if len(sys.argv) > 4 else max(1, len(imgs) // 60)
        idx = list(range(0, len(imgs), step))
        cells = [tile(imgs[i], i) for i in idx] + [blank] * (-len(idx) % 10)
        rows = [np.hstack(cells[k:k + 10]) for k in range(0, len(cells), 10)]
    else:
        rows = [np.hstack([tile(imgs[i], i) if 0 <= i < len(imgs) else blank for i in range(c - 3, c + 4)]) for c in map(int, sys.argv[5:])]
        mode = sys.argv[4]  # fine sheets are named by the caller, e.g. fine-a
    path = ROOT / "data/sheets" / f"{video}_{swing_id}_{mode}.jpg"
    path.parent.mkdir(exist_ok=True)
    cv2.imwrite(str(path), np.vstack(rows), [cv2.IMWRITE_JPEG_QUALITY, 85])
    print(path, f"frames={len(imgs)} fps={fps:.3f} start_ms={start}")


if __name__ == "__main__":
    main()
