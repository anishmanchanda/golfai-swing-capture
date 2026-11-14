"""Third round: try decoding the held poses (address, finish) from saved probabilities, on the Mac, no model needed.

Reads data/swingnet/probs.npz (from `swingnet_finetune.py dump` on Colab): per-frame probabilities from SwingNet ("sn")
and the tuned model ("ft"), each from a model that never saw that clip's video.
Baseline is the hybrid: tuned model for address, toe-up, mid-backswing; SwingNet for the rest; events kept in order.

Each variant has one setting per event. It is chosen leave-one-video-out: fit on the other 6 videos, score the 7th.
- fit "blind": the other videos' blind swings only
- fit "blind+moved": also the other videos' human-reviewed events the owner moved by more than 2 frames
Scores are on the owner's blind marks only.

    .venv/bin/python -I tools/decode_events.py
"""
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
VIDEOS = ["lefty16", "ref09", "korda24", "hcp15", "pro27", "rory40", "raw44"]
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
ADDR, TOE, MFT, FIN = 0, 1, 6, 7


def ordered_frames(probs):
    """Same as swingnet_propose.ordered_frames (copied so this runs without torch)."""
    logp = np.log(probs + 1e-9)
    frames, events = logp.shape
    score = logp[:, 0].copy()
    back = np.zeros((frames, events), dtype=int)
    for e in range(1, events):
        best_so_far = np.maximum.accumulate(score)
        back[:, e] = [int(np.argmax(score[:i + 1])) for i in range(frames)]
        score = best_so_far + logp[:, e]
    path = [int(np.argmax(score))]
    for e in range(events - 1, 0, -1):
        path.append(int(back[path[-1], e]))
    return np.array(path[::-1])


_rows = {}


def hand_speed(v, n, fps, start):
    """Speed of the hands (mean of both wrists) relative to the hips, in torso lengths per second, one value per clip frame.
    From the iPad run's pose (landmarks.csv, about 20 Hz), interpolated to the clip's frames. None when the clip has no pose."""
    if v not in _rows:
        lines = (l for l in open(ROOT / f"data/sessions/{v}/ipad_v4/landmarks.csv") if l[0].isdigit() and ",," not in l and not l.rstrip().endswith(","))
        _rows[v] = np.array([[float(x) for x in l.split(",")] for l in lines])
    t = start + np.arange(n) * 1000 / fps
    r = _rows[v][(_rows[v][:, 0] >= t[0] - 500) & (_rows[v][:, 0] <= t[-1] + 500)]
    if len(r) < 4:
        return None
    hips = (r[:, 9:11] + r[:, 11:13]) / 2
    torso = np.linalg.norm((r[:, 5:7] + r[:, 7:9]) / 2 - hips, axis=1, keepdims=True) + 1e-6
    hands = ((r[:, 1:3] + r[:, 3:5]) / 2 - hips) / torso
    pos = np.stack([np.interp(t, r[:, 0], hands[:, k]) for k in range(2)], 1)
    sp = np.linalg.norm(np.gradient(pos, axis=0), axis=1) * fps
    k = max(1, round(fps / 10))  # ~100 ms running mean; pose is ~20 Hz, so raw frame-to-frame speed is noisy
    return np.convolve(sp, np.ones(2 * k + 1) / (2 * k + 1), mode="same")


def clip(z, v, i, fps, start, ev, proposed, source):
    """(video, id, fps, start_ms, hybrid probs, hybrid picks, {event: label frame}, source, hand speed)."""
    p = z[f"sn_{v}_{i}"].copy()
    p[:, :3] = z[f"ft_{v}_{i}"][:, :3]
    lab = {}
    for e in (ADDR, FIN):
        ms = ev[EVENTS[e]]
        if ms is None:
            continue
        if proposed is not None and (proposed[EVENTS[e]] is None or abs(proposed[EVENTS[e]] - ms) <= 2000 / fps):
            continue  # unmoved human labels are SwingNet's own picks
        lab[e] = (ms - start) * fps / 1000
    return (v, i, fps, start, p, ordered_frames(p[:, :8]), lab, source, hand_speed(v, len(p), fps, start))


def load():
    z = np.load(ROOT / "data/swingnet/probs.npz")
    out = []
    blind = {(s["video"], s["swing_id"]): s for s in json.loads((ROOT / "data/blind/blind.json").read_text())["swings"]}
    for s in json.loads((ROOT / "labels/review/blind/blind_marks.json").read_text())["swings"]:
        if s["status"] == "accepted":
            b = blind[(s["video"], s["swing_id"])]
            out.append(clip(z, s["video"], s["swing_id"], b["fps"], b["start_ms"], s["events_ms"], None, "blind"))
    for v in VIDEOS:
        run = ROOT / f"data/sessions/{v}/ipad_v4"
        start = {r["swing_id"]: r["start_ms"] for r in json.loads((run / "result.json").read_text())["swings"]}
        fps = {r["swing_id"]: r["fps"] for r in json.loads((run / "swingnet.json").read_text())["swings"]}
        for s in json.loads((ROOT / f"labels/review/events/{v}.reviewed.json").read_text())["swings"]:
            if s["status"] == "accepted":
                out.append(clip(z, v, s["swing_id"], fps[s["swing_id"]], start[s["swing_id"]], s["events_ms"], s["proposed_ms"], "moved"))
    return [c for c in out if c[6]]


def window(p, best, e):
    """Where a held pose may sit: address before toe-up; finish after mid-follow-through."""
    return (0, best[TOE] - 1) if e == ADDR else (best[MFT] + 1, len(p) - 1)


def decode(c, kind, e, a):
    p, best, fps = c[4], c[5], c[2]
    if kind == "hybrid":
        return best[e]
    if kind == "shift":  # a in ms
        return int(np.clip(best[e] + round(a * fps / 1000), 0, len(p) - 1))
    lo, hi = window(p, best, e)
    if hi < lo:
        return best[e]
    w = p[lo:hi + 1, e]
    if kind == "still":  # hands still: a = speed limit in torso lengths/s (2 frames in a row)
        sp = c[8]
        if sp is None:
            return best[e]
        slow = sp < a
        both = slow[:-1] & slow[1:]
        if e == FIN:  # first still pair after mid-follow-through
            idx = np.flatnonzero(both[lo:hi])
            return lo + int(idx[0]) if len(idx) else best[e]
        idx = np.flatnonzero(both[:hi])  # address: last still pair before toe-up
        return int(idx[-1]) + 1 if len(idx) else best[e]
    if kind == "prior+still":  # a = (weight, mean gap, sd, speed limit): the prior, but finish only where the hands are still
        sp = c[8]
        lam, mu, sd, lim = a
        f = np.arange(lo, hi + 1)
        gap = (best[TOE] - f if e == ADDR else f - best[MFT]) * 1000 / fps
        score = np.log(w + 1e-4) - lam * 0.5 * ((gap - mu) / sd) ** 2
        if sp is not None and (sp[lo:hi + 1] < lim).any():
            score = np.where(sp[lo:hi + 1] < lim, score, -np.inf)
        return lo + int(np.argmax(score))
    if kind == "prior":  # a = (weight, mean gap ms, sd ms): log probability plus a learned prior on the gap from the neighbouring event
        lam, mu, sd = a
        f = np.arange(lo, hi + 1)
        gap = (best[TOE] - f if e == ADDR else f - best[MFT]) * 1000 / fps
        return lo + int(np.argmax(np.log(w + 1e-4) - lam * 0.5 * ((gap - mu) / sd) ** 2))
    if kind == "plateau":  # earliest frame reaching a x the window's peak
        return lo + int(np.argmax(w >= a * w.max()))
    w = np.where(w >= a * w.max(), w, 0)  # "mean": probability-weighted mean frame of the part above a x peak
    return lo + int(round((w * np.arange(len(w))).sum() / w.sum()))


GRID = {"hybrid": [None], "plateau": [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9], "mean": [0.0, 0.1, 0.2, 0.3, 0.5, 0.7],
        "still": [0.1, 0.15, 0.2, 0.3, 0.4, 0.5, 0.7, 1.0, 1.5], "prior": [0.0, 0.25, 0.5, 1, 2, 4, 8], "shift": [-300, -250, -200, -167, -133, -100, -67, -33, 0, 33]}


def err(c, kind, e, a):
    return abs(decode(c, kind, e, a) - c[6][e])


def fit(train, kind, e):
    """Setting with the most picks within 2 frames; ties broken by the smaller median error."""
    rows = [c for c in train if e in c[6]]
    if kind in ("prior", "prior+still"):  # gap mean and spread from the training labels, then the weight from the grid
        g = [((c[5][TOE] - c[6][e]) if e == ADDR else (c[6][e] - c[5][MFT])) * 1000 / c[2] for c in rows]
        mu, sd = float(np.median(g)), float(max(30.0, 1.4826 * np.median(np.abs(np.array(g) - np.median(g)))))
        cand = [(lam, mu, sd) for lam in GRID["prior"]]
        if kind == "prior+still":
            cand = [x + (lim,) for x in cand for lim in GRID["still"]]
        return min(cand, key=lambda a: (-sum(err(c, kind, e, a) <= 2 for c in rows), np.median([err(c, kind, e, a) for c in rows])))
    return min(GRID[kind], key=lambda a: (-sum(err(c, kind, e, a) <= 2 for c in rows), np.median([err(c, kind, e, a) for c in rows])))


def main():
    clips = load()
    test = [c for c in clips if c[7] == "blind"]
    print(f"{len(test)} blind swings; {sum(len(c[6]) for c in clips if c[7] == 'moved')} moved human events also usable for fitting\n")
    for e in (ADDR, FIN):
        rows = [c for c in test if e in c[6]]
        base = {(c[0], c[1]): err(c, "hybrid", e, None) for c in rows}
        bms = [base[(c[0], c[1])] * 1000 / c[2] for c in rows]
        print(f"{EVENTS[e]}: hybrid within 2 {sum(x <= 2 for x in base.values())}/{len(rows)}, within 5 {sum(x <= 5 for x in base.values())}, median {np.median(bms):.0f} ms")
        for kind in ("plateau", "mean", "shift", "prior", "still", "prior+still"):
            for src in ("blind", "blind+moved"):
                errs, used = {}, []
                for held in VIDEOS:
                    a = fit([c for c in clips if c[0] != held and (c[7] == "blind" or src == "blind+moved")], kind, e)
                    for c in rows:
                        if c[0] == held:
                            errs[(c[0], c[1])] = err(c, kind, e, a)
                            used.append(a)
                ms = [errs[(c[0], c[1])] * 1000 / c[2] for c in rows]
                d = [int(np.sign(base[k] - errs[k])) for k in errs]
                print(f"  {kind:8s} fit {src:12s} within 2 {sum(x <= 2 for x in errs.values()):2d}, within 5 {sum(x <= 5 for x in errs.values()):2d}, "
                      f"median {np.median(ms):4.0f} ms; closer/tie/worse than hybrid {d.count(1)}/{d.count(0)}/{d.count(-1)}; settings used {sorted(set(map(str, used)))[:4]}")
        print("  second test, on events the owner moved in normal review (fit on the other videos' blind swings):")
        mv = [c for c in clips if c[7] == "moved" and e in c[6]]
        mb = {(c[0], c[1]): err(c, "hybrid", e, None) for c in mv}
        print(f"    hybrid   within 2 {sum(x <= 2 for x in mb.values()):2d}/{len(mv)}, median {np.median([mb[(c[0], c[1])] * 1000 / c[2] for c in mv]):4.0f} ms")
        for kind in ("plateau", "prior", "still", "shift", "prior+still"):
            errs = {}
            for held in VIDEOS:
                a = fit([c for c in test if c[0] != held], kind, e)
                errs.update({(c[0], c[1]): err(c, kind, e, a) for c in mv if c[0] == held})
            d = [int(np.sign(mb[k] - errs[k])) for k in errs]
            print(f"    {kind:8s} within 2 {sum(x <= 2 for x in errs.values()):2d}/{len(mv)}, median {np.median([errs[(c[0], c[1])] * 1000 / c[2] for c in mv]):4.0f} ms; closer/tie/worse {d.count(1)}/{d.count(0)}/{d.count(-1)}")
        print()


if __name__ == "__main__":
    main()
