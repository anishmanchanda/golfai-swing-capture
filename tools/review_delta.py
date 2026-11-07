#!/usr/bin/env python3
"""Scores a new run against the owner's review of the old run, and makes a short video of only what changed.

  tools/review_delta.py score ipad ipad_v2              table of every video that has both runs
  tools/review_delta.py video <session> ipad ipad_v2    review/new.mp4 and review/dropped.mp4 in the new run's folder
  tools/review_delta.py --self-test

A new clip that nobody flagged is "unverified", never counted as right. It was missed by the old run but the owner
didn't flag it, so it may be a false clip or a swing the review overlooked. The review wasn't blind.
"""
import json
import sys
from pathlib import Path

LABELS = Path("labels/review/ipad_review.json")
EARLY_S, LATE_S = 3, 4  # a flagged time is a rough position in the video


def seconds(text):
    minutes, secs = text.split(":")
    return int(minutes) * 60 + int(secs)


def swings(session, label):
    path = Path("data/sessions") / session / label / "result.json"
    return [s for s in json.loads(path.read_text())["swings"] if s.get("clip")]


def compare(old, new, notes):
    """Sorts the runs' clips using the review of the old run. Clips are matched when one's impact is inside the other."""
    bad, unsure = set(notes["bad_clips"]), set(notes["unsure_clips"])
    inside = lambda a, b: b["start_ms"] <= a["events_ms"]["impact"] <= b["end_ms"]
    matches = lambda a, b: inside(a, b) or inside(b, a)
    out = {"kept_good": [], "kept_bad": [], "kept_unsure": [], "lost_good": [], "gone_bad": [], "gone_unsure": []}
    used = set()
    for o in old:
        hits = [n["swing_id"] for n in new if matches(o, n)]
        used.update(hits)
        kind = "bad" if o["swing_id"] in bad else "unsure" if o["swing_id"] in unsure else "good"
        out[("kept_" if hits else "lost_" if kind == "good" else "gone_") + kind].append(o["swing_id"])
    until = notes.get("reviewed_until_s", 1e12)
    out["found"], out["still_missed"] = [], []
    for flag in notes["missed"]:
        t = seconds(flag) * 1000
        hit = next((n["swing_id"] for n in new if n["swing_id"] not in used
                    and t - EARLY_S * 1000 <= n["events_ms"]["impact"] <= t + LATE_S * 1000), None)
        if hit is None:
            out["still_missed"].append(flag)
        else:
            used.add(hit)
            out["found"].append(flag)
    rest = [n for n in new if n["swing_id"] not in used]
    out["unverified"] = [n["swing_id"] for n in rest if n["events_ms"]["impact"] <= until * 1000]
    out["unreviewed_part"] = [n["swing_id"] for n in rest if n["events_ms"]["impact"] > until * 1000]
    return out


def score(old_label, new_label):
    labels = json.loads(LABELS.read_text())
    print("video | role | old clips | new clips | good kept | good lost | flagged misses found | false left | unsure left | new unverified | new in unreviewed part")
    for session, notes in labels.items():
        if session.startswith("_") or not (Path("data/sessions") / session / new_label / "DONE").exists():
            continue
        old, new = swings(session, old_label), swings(session, new_label)
        c = compare(old, new, notes)
        print(f"{session} | {notes['role']} | {len(old)} | {len(new)} | {len(c['kept_good'])} | {len(c['lost_good'])} | "
              f"{len(c['found'])}/{len(notes['missed'])} | {len(c['kept_bad'])}/{len(notes['bad_clips'])} | "
              f"{len(c['kept_unsure'])}/{len(notes['unsure_clips'])} | {len(c['unverified'])} | {len(c['unreviewed_part'])}")
        print(f"   lost good clips {c['lost_good']}; false left {c['kept_bad']}; still missed {c['still_missed']}; unverified new clips {c['unverified']}")


def video(session, old_label, new_label):
    import make_review as mr
    notes = json.loads(LABELS.read_text())[session]
    root = Path("data/sessions") / session
    old, new = swings(session, old_label), swings(session, new_label)
    c = compare(old, new, notes)
    out = root / new_label / "review"
    out.mkdir(exist_ok=True)
    ids = set(c["unverified"] + c["unreviewed_part"])
    jobs = [("new.mp4", new_label, [s for s in new if s["swing_id"] in ids], "NEW clip"),
            ("dropped.mp4", old_label, [s for s in old if s["swing_id"] in c["lost_good"]], "DROPPED old clip")]
    for name, label, picked, word in jobs:
        if not picked:
            continue
        probe = next(mr.frames(root / label / picked[0]["clip"], 960, 540)).shape
        enc = mr.encoder(out / name, probe[1], probe[0], 30)
        for s in picked:
            text = f"{session} {word} {s['swing_id']}  original time {mr.clock(s['start_ms'] / 1000)}"
            for frame in mr.frames(root / label / s["clip"], probe[1], probe[0]):
                enc.stdin.write(mr.stamp(frame, text).tobytes())
        enc.stdin.close()
        enc.wait()
    print(session, {k: len(v) for k, v in c.items()})


def self_test():
    def clip(i, start, impact, end):
        return {"swing_id": i, "start_ms": start, "end_ms": end, "events_ms": {"impact": impact}}
    old = [clip(1, 1000, 2000, 4000), clip(2, 10000, 11000, 13000), clip(3, 20000, 21000, 23000)]
    new = [clip(1, 1100, 2100, 3900), clip(2, 30000, 32000, 33000), clip(3, 50000, 51000, 52000), clip(4, 70000, 71000, 72000)]
    c = compare(old, new, {"bad_clips": [2], "unsure_clips": [], "missed": ["0:30", "5:00"], "reviewed_until_s": 60})
    assert c["kept_good"] == [1] and c["lost_good"] == [3] and c["gone_bad"] == [2]
    assert c["found"] == ["0:30"] and c["still_missed"] == ["5:00"]
    assert c["unverified"] == [3] and c["unreviewed_part"] == [4]
    print("ok")


if __name__ == "__main__":
    command = sys.argv[1:]
    if command == ["--self-test"]:
        self_test()
    elif command[:1] == ["score"] and len(command) == 3:
        score(command[1], command[2])
    elif command[:1] == ["video"] and len(command) == 4:
        sys.path.insert(0, str(Path(__file__).parent))
        video(*command[1:])
    else:
        sys.exit(__doc__)
