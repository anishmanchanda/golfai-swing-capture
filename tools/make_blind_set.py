"""Pick 3 swings per video (or, with `held`, N random clips per held-out video) that no person has reviewed, for blind marking in review_events.html.

Writes data/blind/blind.json and hard-links the clips into data/blind/clips (no extra disk).
The picks come from Claude's 'accepted' clips, so they're probably real swings, but the file holds no event times.
"""
import json
import os
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data/blind"
VIDEOS = ["lefty16", "ref09", "korda24", "hcp15", "pro27", "rory40", "raw44"]

rng = random.Random(0)
swings = []


def held_out(names, per):
    """Held-out videos have no AI review: pick `per` clips at random from the iPad run. Some may not be swings; X marks those.
    fps comes from the clip itself. Writes data/blind_new/ so the first blind set stays as it was."""
    import subprocess
    out = ROOT / "data/blind_new"
    (out / "clips").mkdir(parents=True, exist_ok=True)
    for v in names:
        run = ROOT / "data/sessions" / v / "ipad_v4"
        result = [s for s in json.loads((run / "result.json").read_text())["swings"] if s.get("clip")]
        for s in sorted(rng.sample(result, min(per, len(result))), key=lambda s: s["swing_id"]):
            i, name = s["swing_id"], f"clips/{v}_{s['swing_id']:03d}.mp4"
            if not (out / name).exists():
                os.link(run / s["clip"], out / name)
            rate = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=r_frame_rate", "-of", "csv=p=0", str(out / name)],
                                  capture_output=True, text=True).stdout.strip().split("/")
            swings.append({"video": v, "swing_id": i, "clip": name, "fps": float(rate[0]) / float(rate[1]), "start_ms": s["start_ms"], "end_ms": s["end_ms"]})
    rng.shuffle(swings)
    (out / "blind.json").write_text(json.dumps({"swings": swings}, indent=1))
    print(f"{len(swings)} swings in {out}")


if sys.argv[1:2] == ["held"]:  # tools/make_blind_set.py held 15 johnnydtl29 johnnyfo29 ye40 adam22
    held_out(sys.argv[3:], int(sys.argv[2]))
    sys.exit()
(OUT / "clips").mkdir(parents=True, exist_ok=True)
for v in VIDEOS:
    run = ROOT / "data/sessions" / v / "ipad_v4"
    result = {s["swing_id"]: s for s in json.loads((run / "result.json").read_text())["swings"]}
    fps = {s["swing_id"]: s["fps"] for s in json.loads((run / "swingnet.json").read_text())["swings"]}
    ai = json.loads((ROOT / f"labels/review/events/{v}.ai_reviewed.json").read_text())["swings"]
    for i in sorted(rng.sample([s["swing_id"] for s in ai if s["status"] == "accepted"], 3)):
        name = f"clips/{v}_{i:03d}.mp4"
        if not (OUT / name).exists():
            os.link(run / result[i]["clip"], OUT / name)
        swings.append({"video": v, "swing_id": i, "clip": name, "fps": fps[i], "start_ms": result[i]["start_ms"], "end_ms": result[i]["end_ms"]})
rng.shuffle(swings)
(OUT / "blind.json").write_text(json.dumps({"swings": swings}, indent=1))
print(f"{len(swings)} swings in {OUT}")
