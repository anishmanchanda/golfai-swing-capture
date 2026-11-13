#!/usr/bin/env python3
"""Python port of shared/.../SwingDetector.kt, only to explain why a swing was or wasn't found. It's a diagnostic, not the product.
Settings are the Kotlin defaults copied below (Settings.kt is not edited). Same state machine; each reset() logs its reason.

  python3 tools/rule_trace.py <video> [seconds ...]     video = a folder name under data/sessions/*/ipad_v4
    always: validates the port (found impacts against result.json); with seconds: prints the reset reasons near each
"""
import json
import sys
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
S = dict(stillSpeed=0.4, minRise=0.5, riseWindowMs=1500, wakeRise=0.15, settleBand=0.1, minUpright=0.65, topNearFraction=0.85,
         minTopFall=0.3, minAddressHeight=-1.0, impactBand=0.2, reversalFraction=0.6, minBackswingMs=250, maxBackswingMs=4000,
         maxDownswingMs=700, minDownSpeed=2.5, maxHipShift=0.8, maxGapMs=500, speedWindowMs=200, minFollowRise=0.8,
         followWaitMs=1200, relaxedRise=0.3, relaxedHoldMs=500, gapMinRise=1.0, finishStillMs=300, maxFinishHoldMs=1500, maxFollowMs=2500)


import os
if os.environ.get("MIN_FOLLOW_RISE"):  # what-if only: never edits Settings.kt
    S["minFollowRise"] = float(os.environ["MIN_FOLLOW_RISE"])


class P:  # one pose frame
    def __init__(s, r):
        s.t = int(r[0]); v = [float(x) for x in r[1:]]
        s.lw, s.rw, s.ls, s.rs, s.lh, s.rh = (v[0], v[1]), (v[2], v[3]), (v[4], v[5]), (v[6], v[7]), (v[8], v[9]), (v[10], v[11])
        mid = lambda a, b: ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        s.hands, s.hips, sh = mid(s.lw, s.rw), mid(s.lh, s.rh), mid(s.ls, s.rs)
        s.torso = ((sh[0] - s.hips[0]) ** 2 + (sh[1] - s.hips[1]) ** 2) ** 0.5
        s.upright = (s.hips[1] - sh[1]) / s.torso if s.torso > 0 else 0.0


class Detector:
    def __init__(s):
        s.state, s.last, s.lastH, s.maxF = "SEEK", None, 0.0, -9.0
        s.recent, s.torsos, s.lows = deque(), deque(), deque()
        s.rising = False
        s.log, s.swings = [], []

    def reset(s, why, t):
        s.log.append((t, s.state, why))
        s.state, s.rising = "SEEK", False
        s.lows.clear()

    def torso_med(s, x):
        s.torsos.append(x)
        if len(s.torsos) > 9: s.torsos.popleft()
        return sorted(s.torsos)[len(s.torsos) // 2]

    def speed(s, f, torso):
        s.recent.append(f)
        while len(s.recent) > 2 and f.t - s.recent[1].t >= S["speedWindowMs"]: s.recent.popleft()
        a = s.recent[0]; sec = (f.t - a.t) / 1000
        return ((f.hands[0] - a.hands[0]) ** 2 + (f.hands[1] - a.hands[1]) ** 2) ** 0.5 / torso / sec if sec > 0 else 0.0

    def feed(s, f):
        prev = s.last
        if prev is not None and f.t <= prev.t: return
        if f.torso <= 0: return
        s.last = f
        torso = s.torso_med(f.torso)
        h = (f.hips[1] - f.hands[1]) / torso
        ph, s.lastH = s.lastH, h
        if prev is None: return
        gap = f.t - prev.t
        if gap > S["maxGapMs"]:
            if s.state == "FOLLOW" and (s.followRisen or s.peakRise >= S["gapMinRise"]): s.swings.append(("gap", s.impact, f.t))
            s.reset(f"pose gap {gap} ms", f.t); return
        still = s.speed(f, torso) < S["stillSpeed"]
        if s.state == "SEEK": s.seek(f, prev, h, torso)
        elif s.state == "BACKSWING": s.backswing(f, prev, h, ph, torso)
        elif s.state == "DOWNSWING": s.downswing(f, prev, h, ph, torso, gap / 1000)
        else: s.follow(f, h, still)

    def hip_shift(s, f, torso): return max(abs(f.hips[0] - s.aHipX), abs(f.hips[1] - s.aHipY)) / torso

    def seek(s, f, prev, h, torso):
        s.lows.append((f, h))
        while f.t - s.lows[0][0].t > S["riseWindowMs"]: s.lows.popleft()
        lowest = min(x[1] for x in s.lows)
        s.rising = h - lowest >= S["wakeRise"]
        if h - lowest < S["minRise"]: return
        base = [x for x in s.lows if x[1] <= lowest + S["settleBand"]][-1]
        if base[1] < S["minAddressHeight"]: return s.reset("address hands lower than -1.0 (bending)", f.t)
        if base[0].upright < S["minUpright"]: return s.reset(f"not upright at address ({base[0].upright:.2f} < 0.65)", f.t)
        s.aMs, s.aH, s.aHipX, s.aHipY = base[0].t, base[1], base[0].hips[0], base[0].hips[1]
        s.peakRise, s.topMs, s.nearTop, s.peakDown = h - s.aH, f.t, f.t, 0.0
        if s.hip_shift(f, torso) > S["maxHipShift"]: return s.reset("hips moved (walking)", f.t)
        s.state = "BACKSWING"

    def backswing(s, f, prev, h, ph, torso):
        rise = h - s.aH
        if rise > s.peakRise: s.peakRise, s.topMs = rise, f.t
        near = rise >= s.peakRise * S["topNearFraction"] or s.peakRise - rise < S["minTopFall"]
        if near: s.nearTop = f.t
        if s.hip_shift(f, torso) > S["maxHipShift"]: return s.reset("hips moved (walking)", f.t)
        if f.t - s.aMs > S["maxBackswingMs"]: return s.reset("backswing over 4 s", f.t)
        if s.peakRise >= S["minRise"] and not near:
            if s.topMs - s.aMs < S["minBackswingMs"] and s.nearTop - s.aMs < S["minBackswingMs"]: return s.reset("backswing under 250 ms", f.t)
            s.state, s.peakDown = "DOWNSWING", 0.0
            s.downswing(f, prev, h, ph, torso, (f.t - prev.t) / 1000)

    def downswing(s, f, prev, h, ph, torso, dt):
        s.peakDown = max(s.peakDown, (ph - h) / dt)
        if f.t - s.nearTop > S["maxDownswingMs"]: return s.reset("downswing over 700 ms", f.t)
        if s.hip_shift(f, torso) > S["maxHipShift"]: return s.reset("hips moved (walking)", f.t)
        band = h <= s.aH + S["impactBand"]
        prise = ph - s.aH
        rev = h > ph and prise < s.peakRise * S["reversalFraction"]
        if not band and not rev: return
        if s.peakDown < S["minDownSpeed"]: return s.reset(f"downswing too slow ({s.peakDown:.2f} < 2.5 torso/s)", f.t)
        if band:
            span = ph - h; fr = min(1, max(0, (ph - (s.aH + S["impactBand"])) / span)) if span > 0 else 1.0
            s.impact = int(prev.t + (f.t - prev.t) * fr + S["impactBand"] / s.peakDown * 1000)
        else:
            s.impact = min(prev.t + int(max(prise, 0) / s.peakDown * 1000), f.t)
        s.followRisen, s.stillSince, s.relaxedSince, s.maxF = False, -1, -1, -9.0
        s.state = "FOLLOW"

    def follow(s, f, h, still):
        rise = h - s.aH
        if not s.followRisen:
            s.maxF = max(s.maxF, rise)
            if rise >= S["minFollowRise"]: s.followRisen = True
            elif f.t - s.impact > S["followWaitMs"]: s.reset(f"no second rise after impact (best {s.maxF:.2f} above address, 0.80 needed)", f.t)
            return
        if rise <= S["relaxedRise"]:
            if s.relaxedSince < 0: s.relaxedSince = f.t
            if f.t - s.relaxedSince >= S["relaxedHoldMs"]: return s.done(f.t)
        else: s.relaxedSince = -1
        if still:
            if s.stillSince < 0: s.stillSince = f.t
            if f.t - s.stillSince >= S["maxFinishHoldMs"]: s.done(f.t)
            return
        if s.stillSince >= 0 and f.t - s.stillSince >= S["finishStillMs"]: return s.done(f.t)
        s.stillSince = -1
        if f.t - s.impact > S["maxFollowMs"]: s.done(f.t)

    def done(s, t):
        s.swings.append(("ok", s.impact, t)); s.state, s.rising = "SEEK", False; s.lows.clear()


def run(video):
    rows = [l.strip().split(",") for l in open(ROOT / f"data/sessions/{video}/ipad_v4/landmarks.csv") if l[0].isdigit()]
    d = Detector()
    for r in rows:
        if len(r) == 13 and all(x.strip() for x in r): d.feed(P(r))
    return d


if __name__ == "__main__":
    video = sys.argv[1]
    d = run(video)
    ref = sorted(s["events_ms"]["impact"] for s in json.load(open(ROOT / f"data/sessions/{video}/ipad_v4/result.json"))["swings"])
    mine = sorted(x[1] for x in d.swings)
    hit = sum(any(abs(a - b) <= 500 for b in mine) for a in ref)
    print(f"{video}: iPad clips {len(ref)}, port found {len(mine)}, iPad impacts matched within 0.5 s: {hit}")
    for sec in map(float, sys.argv[2:]):
        near = [(t, st, w) for t, st, w in d.log if sec - 1.5 <= t / 1000 <= sec + 3.5]
        print(f"  around {sec:.1f} s:", near if near else "no reset logged (rule never left SEEK, or swing found)")
