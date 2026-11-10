"""Pick 3 swings per video that no person has reviewed, for blind marking in review_events.html.

Writes data/blind/blind.json and hard-links the clips into data/blind/clips (no extra disk).
The picks come from Claude's 'accepted' clips, so they're probably real swings, but the file holds no event times.
"""
import json
import os
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data/blind"
VIDEOS = ["lefty16", "ref09", "korda24", "hcp15", "pro27", "rory40", "raw44"]

rng = random.Random(0)
(OUT / "clips").mkdir(parents=True, exist_ok=True)
swings = []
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
