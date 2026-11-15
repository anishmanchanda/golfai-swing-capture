#!/usr/bin/env python3
"""A blind swing / not-a-swing check of the short-finish change, for the owner (about 15 minutes).

Clips: every swing the new short-finish check adds on the 4 held-out videos, plus 15 ordinary swings, shuffled so
the reviewer can't tell which is which. Clip bounds are the ones the new rule would save (750 ms pre-roll), cut
from the source video. Swings come from the Kotlin replay of the iPad's pose (<replay dir>/<video>/swings.json,
made with `gradlew :shared:run`), which matches the Swift and Python copies.

  python3 tools/make_swing_check.py <replay dir>     -> data/swing_check/index.html (open in Chrome), key.json
Marks are downloaded from the page as swing_check_marks.json; score with --score <marks.json>.
"""
import json
import random
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data/swing_check"
VIDEOS = ["johnnyfo29", "johnnydtl29", "ye40", "adam22"]
CHOICES = ["shot (ball hit)", "practice swing", "not a swing", "can't tell"]


def build(replay):
    rng = random.Random(15)
    short, normal = [], []
    for v in VIDEOS:
        for s in json.loads((Path(replay) / v / "swings.json").read_text())["swings"]:
            (short if s["x_short_finish"] else normal).append((v, s))
    picks = [(v, s, True) for v, s in short] + [(v, s, False) for v, s in rng.sample(normal, 15)]
    rng.shuffle(picks)
    (OUT / "clips").mkdir(parents=True, exist_ok=True)
    key = []
    for n, (v, s, sf) in enumerate(picks, 1):
        name = f"clips/{n:02d}.mp4"
        start, end = s["start_ms"] / 1000, s["end_ms"] / 1000
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{start:.3f}", "-i", str(ROOT / f"data/sessions/{v}/video.mp4"),
                        "-t", f"{end - start:.3f}", "-an", "-vf", "scale=-2:480", "-c:v", "libx264", "-crf", "26",
                        "-preset", "veryfast", str(OUT / name)], check=True)
        key.append({"n": n, "video": v, "start_ms": s["start_ms"], "end_ms": s["end_ms"],
                    "impact_ms": s["events"]["impact"]["t_ms"], "short_finish": sf})
    (OUT / "key.json").write_text(json.dumps(key, indent=1))
    page = (ROOT / "tools/swing_check.html").read_text().replace("__N__", str(len(key))).replace("__CHOICES__", json.dumps(CHOICES))
    (OUT / "index.html").write_text(page)
    print(f"{len(key)} clips ({len(short)} short-finish, 15 ordinary) -> {OUT / 'index.html'}")


def score(marks_file):
    key = {k["n"]: k for k in json.loads((OUT / "key.json").read_text())}
    marks = json.loads(Path(marks_file).read_text())["marks"]
    for sf in (True, False):
        got = [marks.get(str(n)) for n, k in key.items() if k["short_finish"] == sf]
        print(("short-finish" if sf else "ordinary"), len(got), {c: got.count(c) for c in CHOICES + [None]})


if __name__ == "__main__":
    score(sys.argv[2]) if sys.argv[1] == "--score" else build(sys.argv[1])
