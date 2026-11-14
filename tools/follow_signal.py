#!/usr/bin/env python3
"""Which signal tells a real short-finish swing from a waggle? Diagnostic only; Settings.kt and the rule are untouched.

Runs the rule port (rule_trace.py) and logs features for every swing that reached impact: the ones the rule
kept, and the ones it dropped for "no second rise after impact". Labels the dropped ones from my frame checks
(missed_swings.md): real = one of the full swings I saw with no iPad clip; false = an extra clip at minFollowRise
0.6 that the frames showed was not a swing. Everything else dropped is unlabelled.

  python3 tools/follow_signal.py            -> data/sheets/follow_features.json and a summary
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rule_trace as r

ROOT = r.ROOT
VIDEOS = ["johnnyfo29", "johnnydtl29", "ye40", "adam22"]
# Full swings with no iPad clip, seconds (missed_swings.md). Times are strip centres, so matched loosely.
MISSED = {"johnnyfo29": [201, 236, 261, 284, 310, 330, 458, 732, 1193, 1598], "johnnydtl29": [],
          "ye40": [637, 1340, 1434, 1436, 1816],
          "adam22": [12.8, 45.6, 48.4, 69.9, 82.8, 105.8, 213.6, 248.2, 458.4, 466.5, 923.2, 964.6, 1131.9, 1259.8, 1302.9]}
# Extra clips at minFollowRise 0.6 that the frames showed were real swings (impact s); the other extras were not swings.
REAL_EXTRA = {"johnnyfo29": [262], "johnnydtl29": [], "ye40": [1341], "adam22": [13.6, 49.7, 923.2, 387.7, 420.1]}


class D(r.Detector):
    def __init__(s):
        super().__init__()
        s.v, s.rows, s.inF = 0.0, [], False

    def speed(s, f, torso):
        s.v = super().speed(f, torso)
        return s.v

    def downswing(s, f, prev, h, ph, torso, dt):
        super().downswing(f, prev, h, ph, torso, dt)
        if s.state == "FOLLOW" and not s.inF:
            s.inF, s.vAfter, s.dxAfter, s.x0, s.torsoNow = True, 0.0, 0.0, f.hands[0], torso

    def follow(s, f, h, still):
        if f.t - s.impact <= 500:
            s.vAfter = max(s.vAfter, s.v)
            s.dxAfter = max(s.dxAfter, abs(f.hands[0] - s.x0) / s.torsoNow)
        super().follow(f, h, still)

    def feats(s, kept):
        return dict(kept=kept, impact=s.impact, peakDown=round(s.peakDown, 2), topRise=round(s.peakRise, 2),
                    backMs=s.topMs - s.aMs, downMs=s.impact - s.topMs, followRise=round(s.maxF, 2),
                    vAfter=round(s.vAfter, 2), dxAfter=round(s.dxAfter, 2), addrH=round(s.aH, 2))

    def reset(s, why, t):
        if s.state == "FOLLOW" and why.startswith("no second rise"):
            s.rows.append(s.feats(False))
        s.inF = False
        super().reset(why, t)

    def done(s, t):
        s.rows.append(s.feats(True))
        s.inF = False
        super().done(t)


def run(video):
    rows = [l.strip().split(",") for l in open(ROOT / f"data/sessions/{video}/ipad_v4/landmarks.csv") if l[0].isdigit()]
    d = D()
    for x in rows:
        if len(x) == 13 and all(y.strip() for y in x): d.feed(r.P(x))
    return d.rows


def label(video, row):
    t = row["impact"] / 1000
    if row["kept"]: return "kept"
    if any(-1.5 <= t - m <= 2.5 for m in MISSED[video]) or any(abs(t - m) <= 1.0 for m in REAL_EXTRA[video]): return "real"
    if row["followRise"] >= 0.6: return "false"  # every extra at 0.6 was frame-checked
    return "unlabelled"


if __name__ == "__main__":
    out = []
    for v in VIDEOS:
        for row in run(v):
            row.update(video=v, label=label(v, row)); out.append(row)
    json.dump(out, open(ROOT / "data/sheets/follow_features.json", "w"), indent=0)
    import statistics as st
    for lab in ["kept", "real", "false", "unlabelled"]:
        g = [x for x in out if x["label"] == lab]
        print(f"{lab:11s} n={len(g):4d}", "  ".join(
            f"{k} {st.median(x[k] for x in g):.2f} [{sorted(x[k] for x in g)[len(g) // 10]:.2f}-{sorted(x[k] for x in g)[len(g) * 9 // 10]:.2f}]"
            for k in ["peakDown", "topRise", "backMs", "downMs", "followRise", "vAfter", "dxAfter"]) if g else "")
