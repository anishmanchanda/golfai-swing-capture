"""Pick about 50 AI-reviewed clips for the owner to check in review_events.html (re-check mode).

- Every clip Claude called unsure, no swing or practice.
- Every finish Claude moved to exactly mid-follow-through + 22 frames (some were set by rule, not by eye).
- The 2 swings per video where SwingNet is least sure of address, since address is its weakest event.

Writes data/recheck/recheck.json and hard-links the clips into data/recheck/clips (no extra disk).
Proposals shown are Claude's AI-reviewed times. Blind-set clips are left out, so they stay blind.
"""
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data/recheck"
VIDEOS = ["lefty16", "ref09", "korda24", "hcp15", "pro27", "rory40", "raw44"]
ADDRESS_PER_VIDEO = 2
WHY = {"unsure": "Claude couldn't judge it", "no_swing": "Claude said no swing", "practice": "Claude said practice swing (no ball)"}

blind = {(s["video"], s["swing_id"]) for s in json.loads((ROOT / "data/blind/blind.json").read_text())["swings"]}
(OUT / "clips").mkdir(parents=True, exist_ok=True)
flagged, address = [], []
for v in VIDEOS:
    run = ROOT / "data/sessions" / v / "ipad_v4"
    result = {s["swing_id"]: s for s in json.loads((run / "result.json").read_text())["swings"]}
    net = {s["swing_id"]: s for s in json.loads((run / "swingnet.json").read_text())["swings"]}
    ai = [s for s in json.loads((ROOT / f"labels/review/events/{v}.ai_reviewed.json").read_text())["swings"] if (v, s["swing_id"]) not in blind]

    def entry(s, why):
        i, n = s["swing_id"], net[s["swing_id"]]
        name = f"clips/{v}_{i:03d}.mp4"
        if not (OUT / name).exists():
            os.link(run / result[i]["clip"], OUT / name)
        return {"video": v, "swing_id": i, "clip": name, "fps": n["fps"], "start_ms": result[i]["start_ms"], "end_ms": result[i]["end_ms"],
                "proposed_ms": s["events_ms"], "confidence": n["confidence"], "in_order": n.get("in_order", True), "why": why}

    for s in ai:
        e = s["events_ms"]
        if s["status"] in WHY:
            flagged.append(entry(s, WHY[s["status"]]))
        elif "finish" in s["changed"] and e["finish"] and e["mid_follow_through"] and abs(e["finish"] - e["mid_follow_through"] - 22000 / net[s["swing_id"]]["fps"]) <= 1:
            flagged.append(entry(s, "Claude moved finish, maybe by rule (mid-follow-through + 22 frames): check it's the held end pose"))
    accepted = sorted((s for s in ai if s["status"] == "accepted" and "finish" not in s["changed"]), key=lambda s: net[s["swing_id"]]["confidence"]["address"])
    address += [entry(s, "SwingNet is unsure of address here: check address most carefully") for s in accepted[:ADDRESS_PER_VIDEO]]

swings = flagged + address
(OUT / "recheck.json").write_text(json.dumps({"swings": swings}, indent=1))
print(f"{len(flagged)} flagged + {len(address)} address = {len(swings)} clips in {OUT}")
