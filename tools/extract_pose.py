#!/usr/bin/env python3
"""Cache pose for one video, so the swing rule can be re-run over it in seconds.

    python3 tools/extract_pose.py data/session_01.mp4 --model data/pose_landmarker_lite.task \
        --out data/session_01.landmarks.csv

Coordinates are full-frame pixels with y down. A frame with a low-confidence torso gets blank columns.
"""
import argparse
import csv

MIN_VISIBILITY = 0.5
# MediaPipe Pose landmark indices, in the column order of shared/.../Replay.kt.
JOINTS = {"lw": 15, "rw": 16, "ls": 11, "rs": 12, "lh": 23, "rh": 24}
# Wrists aren't filtered: in a grip one hides the other, so low visibility is normal
# (median 0.37 on ref 10), and requiring it discarded about 80% of good frames.
BODY_JOINTS = ("ls", "rs", "lh", "rh")


def row_for(t_ms, landmarks, width, height, roi=(0.0, 0.0, 1.0, 1.0)):
    """One CSV row in full-frame pixels. Blank when the torso isn't confidently seen."""
    if not landmarks or any(landmarks[JOINTS[j]].visibility < MIN_VISIBILITY for j in BODY_JOINTS):
        return [t_ms] + [""] * (2 * len(JOINTS))
    rx, ry, rw, rh = roi
    points = [landmarks[i] for i in JOINTS.values()]
    return [t_ms] + [
        round(v, 2) for p in points for v in ((rx + p.x * rw) * width, (ry + p.y * rh) * height)
    ]


def parse_roi(text):
    """x,y,w,h as fractions of the frame: the golfer's hitting area."""
    x, y, w, h = (float(v) for v in text.split(","))
    if not (0 <= x < 1 and 0 <= y < 1 and 0 < w <= 1 - x + 1e-9 and 0 < h <= 1 - y + 1e-9):
        raise argparse.ArgumentTypeError(f"bad roi {text}: expected x,y,w,h fractions inside the frame")
    return x, y, w, h


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("video")
    parser.add_argument("--model", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--roi", type=parse_roi, default=(0.0, 0.0, 1.0, 1.0),
                        help="hitting area as x,y,w,h fractions; pose only looks here")
    args = parser.parse_args()

    import cv2  # imported here so --help works without the heavy dependencies
    import mediapipe as mp
    from mediapipe.tasks.python import BaseOptions
    from mediapipe.tasks.python.vision import PoseLandmarker, PoseLandmarkerOptions, RunningMode

    capture = cv2.VideoCapture(args.video)
    if not capture.isOpened():
        raise SystemExit(f"cannot open {args.video}")
    fps = capture.get(cv2.CAP_PROP_FPS)
    width = int(capture.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(capture.get(cv2.CAP_PROP_FRAME_HEIGHT))
    frame_count = capture.get(cv2.CAP_PROP_FRAME_COUNT)
    duration_ms = int(frame_count / fps * 1000) if fps else 0

    options = PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=args.model),
        running_mode=RunningMode.VIDEO,
    )
    header = ["t_ms"] + [f"{name}{axis}" for name in JOINTS for axis in "xy"]
    last_t = -1
    with PoseLandmarker.create_from_options(options) as landmarker, open(args.out, "w", newline="") as out:
        out.write(f"# video={args.video.split('/')[-1]}\n# fps={fps}\n# duration_ms={duration_ms}\n")
        writer = csv.writer(out)
        writer.writerow(header)
        while True:
            ok, frame = capture.read()
            if not ok:
                break
            t_ms = max(int(capture.get(cv2.CAP_PROP_POS_MSEC)), last_t + 1)  # must strictly increase
            last_t = t_ms
            rx, ry, rw, rh = args.roi
            crop = frame[int(ry * height):int((ry + rh) * height), int(rx * width):int((rx + rw) * width)]
            image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(crop, cv2.COLOR_BGR2RGB))
            found = landmarker.detect_for_video(image, t_ms).pose_landmarks
            writer.writerow(row_for(t_ms, found[0] if found else None, width, height, args.roi))
    capture.release()


if __name__ == "__main__":
    main()
