#!/usr/bin/env python3
"""Top and finish decoders: fit on the 7 old videos' human marks, test once on the owner's 56 held-out blind marks.

  python3 tools/test_top_finish.py

Saved probabilities only (data/swingnet/probs.npz, probs_new.npz); numpy, light. Changes nothing that ships.
Top: SwingNet's pick vs a fixed shift vs the earliest frame reaching a x the peak (plateau start), between
mid-backswing and mid-downswing. Fitted on the 18 old blind tops (the only honest old top labels).
Finish: the timing prior's weight, fitted on old blind + moved finishes (as in decode_events.py), vs the shipped weight 8.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decode_events as de  # noqa: E402

ROOT = de.ROOT
TOP, MB, MD, MFT, FIN = 3, 2, 4, 6, 7
SHIFTS = [-200, -167, -133, -100, -83, -67, -50, -33, -17, 0]
PLATEAU = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0]
WEIGHTS = [0.0, 0.25, 0.5, 1, 2, 4, 8]


def top_pick(p, best, fps, kind, a):
    if kind == "shift":
        return int(np.clip(best[TOP] + round(a * fps / 1000), 0, len(p) - 1))
    lo, hi = best[MB] + 1, best[MD] - 1
    if hi < lo:
        return best[TOP]
    w = p[lo:hi + 1, TOP]
    return lo + int(np.argmax(w >= a * w.max()))


def fin_pick(p, best, fps, lam, mu=480, sd=128):
    lo, hi = best[MFT] + 1, len(p) - 1
    if hi < lo:
        return best[FIN]
    f = np.arange(lo, hi + 1)
    return lo + int(np.argmax(np.log(p[lo:hi + 1, FIN] + 1e-4) - lam * 0.5 * (((f - best[MFT]) * 1000 / fps - mu) / sd) ** 2))


def hybrid(z, key):
    p = z[f"sn_{key}"].copy()
    p[:, :3] = z[f"ft_{key}"][:, :3]
    return p, de.ordered_frames(p[:, :8])


def rows(z, marks, clips, event):
    out = []
    for m in marks:
        ms = m["events_ms"].get(de.EVENTS[event])
        if m["status"] != "accepted" or ms is None:
            continue
        c = clips[(m["video"], m["swing_id"])]
        p, best = hybrid(z, f"{m['video']}_{m['swing_id']}")
        out.append((m["video"], p, best, c["fps"], (ms - c["start_ms"]) * c["fps"] / 1000))
    return out


def score(rs, pick):
    e = np.array([abs(pick(p, b, fps) - lab) for _, p, b, fps, lab in rs])
    ms = np.array([abs(pick(p, b, fps) - lab) * 1000 / fps for _, p, b, fps, lab in rs])
    return int((np.round(e) <= 2).sum()), float(np.median(ms)), e


def best_setting(rs, grid, make):
    return min(grid, key=lambda a: (-score(rs, make(a))[0], score(rs, make(a))[1]))


def main():
    old_z, new_z = np.load(ROOT / "data/swingnet/probs.npz"), np.load(ROOT / "data/swingnet/probs_new.npz")
    old_clips = {(s["video"], s["swing_id"]): s for s in json.loads((ROOT / "data/blind/blind.json").read_text())["swings"]}
    new_clips = {(s["video"], s["swing_id"]): s for s in json.loads((ROOT / "data/blind_new/blind.json").read_text())["swings"]}
    old = json.loads((ROOT / "labels/review/blind/blind_marks.json").read_text())["swings"]
    new = json.loads((ROOT / "labels/review/blind_new/blind_marks.json").read_text())["swings"]

    print("TOP: fit on 18 old blind tops (all 7 videos), test once on the 56 held-out tops")
    tr, te = rows(old_z, old, old_clips, TOP), rows(new_z, new, new_clips, TOP)
    base = score(te, lambda p, b, fps: b[TOP])
    print(f"  SwingNet top          train {score(tr, lambda p, b, fps: b[TOP])[0]:2d}/{len(tr)}   test {base[0]:2d}/{len(te)}, median {base[1]:.0f} ms")
    for kind, grid in (("shift", SHIFTS), ("plateau", PLATEAU)):
        a = best_setting(tr, grid, lambda a: (lambda p, b, fps: top_pick(p, b, fps, kind, a)))
        tr_s = score(tr, lambda p, b, fps: top_pick(p, b, fps, kind, a))
        te_s = score(te, lambda p, b, fps: top_pick(p, b, fps, kind, a))
        d = np.sign(base[2] - te_s[2])
        print(f"  {kind:7s} a={a:<6}      train {tr_s[0]:2d}/{len(tr)}   test {te_s[0]:2d}/{len(te)}, median {te_s[1]:.0f} ms; "
              f"closer/tie/worse vs SwingNet {int((d > 0).sum())}/{int((d == 0).sum())}/{int((d < 0).sum())}")
    signed = [lab - b[TOP] for _, p, b, fps, lab in tr]
    print(f"  old blind tops, owner minus SwingNet (frames): median {np.median(signed):+.1f}")

    print("\nFINISH: weight fitted on old blind + moved finishes (decode_events.load), test once on the 56 held-out finishes")
    fin_tr = [c for c in de.load() if FIN in c[6]]

    def tr_score(lam):
        e = np.array([abs(fin_pick(c[4], c[5], c[2], lam) - c[6][FIN]) for c in fin_tr])
        return int((np.round(e) <= 2).sum()), float(np.median(e))

    lam = min(WEIGHTS, key=lambda l: (-tr_score(l)[0], tr_score(l)[1]))
    te = rows(new_z, new, new_clips, FIN)
    sn = score(te, lambda p, b, fps: b[FIN])
    print(f"  SwingNet finish                     test {sn[0]:2d}/{len(te)}, median {sn[1]:.0f} ms")
    for name, l in (("fitted on old videos", lam), ("shipped (8)", 8)):
        s = score(te, lambda p, b, fps: fin_pick(p, b, fps, l))
        d = np.sign(sn[2] - s[2])
        print(f"  weight {l:<5} {name:21s} train {tr_score(l)[0]:2d}/{len(fin_tr)}   test {s[0]:2d}/{len(te)}, median {s[1]:.0f} ms; "
              f"closer/tie/worse vs SwingNet {int((d > 0).sum())}/{int((d == 0).sum())}/{int((d < 0).sum())}")
    print("  every weight, for reference only (not a selection):")
    for l in WEIGHTS:
        s = score(te, lambda p, b, fps: fin_pick(p, b, fps, l))
        print(f"    w={l:<5} train {tr_score(l)[0]:2d}/{len(fin_tr)}   test {s[0]:2d}/{len(te)}, median {s[1]:.0f} ms")


if __name__ == "__main__":
    main()
