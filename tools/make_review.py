#!/usr/bin/env python3
"""Makes two videos for checking a run by eye, instead of labelling from scratch.

  clips.mp4      every saved clip in a row, numbered: spot the ones with no swing in them
  leftovers.mp4  the original with the clips and still stretches removed: spot swings the app missed

Times on screen are from the original video.

  tools/make_review.py <session> <label>      e.g. tools/make_review.py hcp15 ipad
"""
import json
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np

HEIGHT = 540
SMALL = (160, 90)
PIXEL_CHANGE = 15     # out of 255, on the small grey frame
MOST_PIXELS = 80      # changed pixels that always count as movement; a smaller golfer (korda24) sets it lower, see main
MARGIN_S = 1.5        # kept either side of any movement


def clock(seconds):
    return f"{int(seconds) // 60:02d}:{int(seconds) % 60:02d}"


def keep_frames(moving, spans, fps):
    """Which frames go in the leftovers: near movement and outside every clip. spans are (start_ms, end_ms)."""
    margin = int(MARGIN_S * fps)
    keep = np.convolve(np.asarray(moving, dtype=int), np.ones(2 * margin + 1, dtype=int), "same") > 0
    for start_ms, end_ms in spans:
        keep[int(start_ms * fps / 1000):int(end_ms * fps / 1000) + 1] = False
    return keep


def frames(path, width, height):
    """Yields decoded frames at this size, without reading the whole file into memory."""
    proc = subprocess.Popen(["ffmpeg", "-v", "error", "-i", str(path), "-vf", f"scale={width}:{height}",
                             "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], stdout=subprocess.PIPE)
    size = width * height * 3
    while len(raw := proc.stdout.read(size)) == size:
        yield np.frombuffer(raw, np.uint8).reshape(height, width, 3).copy()
    proc.wait()


def encoder(path, width, height, fps):
    return subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24",
                             "-s", f"{width}x{height}", "-r", str(fps), "-i", "-",
                             "-c:v", "h264_videotoolbox" if sys.platform == "darwin" else "libx264",
                             "-b:v", "1800k", "-pix_fmt", "yuv420p", str(path)],
                            stdin=subprocess.PIPE)


def stamp(frame, text):
    cv2.rectangle(frame, (0, 0), (frame.shape[1], 34), (0, 0, 0), -1)
    cv2.putText(frame, text, (10, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.75, (255, 255, 255), 2, cv2.LINE_AA)
    return frame


def main(session, label):
    root = Path("data/sessions") / session
    run = root / label
    video = root / "video.mp4"
    swings = [s for s in json.loads((run / "result.json").read_text())["swings"] if s.get("clip")]
    probe = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries",
                                     "stream=width,height,r_frame_rate", "-of", "csv=p=0", str(video)], text=True)
    w, h, rate = probe.strip().split(",")
    top, bottom = rate.split("/")
    fps = int(top) / int(bottom)
    width = int(int(w) * HEIGHT / int(h)) // 2 * 2
    out = run / "review"
    out.mkdir(exist_ok=True)

    # First pass, small: where is anything moving?
    changed, last = [], None
    for frame in frames(video, *SMALL):
        grey = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        changed.append(0 if last is None else int((cv2.absdiff(grey, last) > PIXEL_CHANGE).sum()))
        last = grey
    # A missed swing may be smaller than any found one, so movement means half the weakest found swing's peak.
    counts = np.asarray(changed)
    weakest = min(counts[int(s["events_ms"]["address"] * fps / 1000):int(s["events_ms"]["finish"] * fps / 1000) + 1].max()
                  for s in swings) if swings else 2 * MOST_PIXELS
    moving = counts >= min(MOST_PIXELS, weakest // 2)
    # The check on the still-removal: it must not cut the moving part of any swing the app did find.
    near = keep_frames(moving, [], fps)
    cut = sum(not near[int(s["events_ms"]["top"] * fps / 1000):int(s["events_ms"]["impact"] * fps / 1000) + 1].all()
              for s in swings)
    print(f"{session}: weakest swing {weakest}, threshold {min(MOST_PIXELS, weakest // 2)}, "
          f"{cut} of {len(swings)} found swings have top-to-impact counted as still (want 0)")

    keep = keep_frames(moving, [(s["start_ms"], s["end_ms"]) for s in swings], fps)
    enc = encoder(out / "leftovers.mp4", width, HEIGHT, fps)
    for i, frame in enumerate(frames(video, width, HEIGHT)):
        if i < len(keep) and keep[i]:
            enc.stdin.write(stamp(frame, f"{session} leftovers  original time {clock(i / fps)}").tobytes())
    enc.stdin.close()
    enc.wait()

    enc = encoder(out / "clips.mp4", width, HEIGHT, fps)
    for s in swings:
        text = f"{session} clip {s['swing_id']} of {swings[-1]['swing_id']}  original time {clock(s['start_ms'] / 1000)}"
        for frame in frames(run / s["clip"], width, HEIGHT):
            enc.stdin.write(stamp(frame, text).tobytes())
    enc.stdin.close()
    enc.wait()

    clip_ms = sum(s["end_ms"] - s["start_ms"] for s in swings)
    print(f"{session}: {len(swings)} clips ({clip_ms / 60000:.1f} min), {len(moving) / fps / 60:.1f} min video, "
          f"leftovers {keep.sum() / fps / 60:.1f} min")


def self_test():
    moving = [False] * 100
    moving[50] = True
    keep = keep_frames(moving, [(1600, 1700)], 30)  # 1.5 s margin at 30 fps: frames 5..95 near movement
    assert not keep[4] and keep[5] and keep[47] and not keep[48] and not keep[51] and keep[52] and keep[95] and not keep[96]
    assert clock(754) == "12:34"
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
    else:
        main(*sys.argv[1:3])
