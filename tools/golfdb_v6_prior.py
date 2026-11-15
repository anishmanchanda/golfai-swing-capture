"""Timing priors fitted on GolfDB's training labels only (split != 1), then the saved test probabilities rescored."""
# Usage: data/swingnet/venv/bin/python -I tools/golfdb_v6_prior.py <probs dir from tools/golfdb_v6.py colab>. Disclosed experiment; see results/golfdb/README.md.
import sys, json, statistics as st, numpy as np, pandas as pd
sys.path.insert(0, "/Users/anishmanchanda/Documents/Github/golfAI/tools")
from swingnet_propose import held_prior, ordered_frames, HELD_PRIOR
df = pd.read_pickle("data/swingnet/dl/golfdb/data/golfDB.pkl")
train = df[df.split != 1]
fit = {}
for slow in (0, 1):
    t = train[train.slow == slow]
    ev = np.stack(t.events.values)  # start, 8 events, end; ~30 fps frame numbers
    a = (ev[:, 2] - ev[:, 1]) * 1000 / 30  # toe-up minus address
    f = (ev[:, 8] - ev[:, 7]) * 1000 / 30  # finish minus mid-follow-through
    fit[slow] = {0: (HELD_PRIOR[0][0], float(np.median(a)), float(np.percentile(a, 75) - np.percentile(a, 25)) / 1.349),
                 7: (HELD_PRIOR[7][0], float(np.median(f)), float(np.percentile(f, 75) - np.percentile(f, 25)) / 1.349)}
    print("slow" if slow else "real-time", len(t), "train clips; address gap", round(fit[slow][0][1]), "sd", round(fit[slow][0][2]),
          "; finish gap", round(fit[slow][7][1]), "sd", round(fit[slow][7][2]), "  (owner-fitted: 490/104, 480/128)")
P = sys.argv[1]
clips = json.load(open(f"{P}/windows.json"))
rows = {}
for i, w in clips.items():
    z = np.load(f"{P}/{i}.npz"); ev, fps = w["events"], w["fps"]
    tol = max(round((ev[6] - ev[1]) / 30), 1)
    for win in ("gdb", "full", "low"):
        for how in ("v6", "v6_gdbprior"):
            k = (w["slow"], win, how)
            if f"{win}_b" not in z:
                rows.setdefault(k, []).append([0] * 8); continue
            p = z[f"{win}_b"].astype(float); p[:, :3] = z[f"{win}_t"][:, :3]
            best = held_prior(p, ordered_frames(p[:, :8]), fps, fit[w["slow"]] if how == "v6_gdbprior" else None)
            pred = int(z[f"{win}_first"]) + best
            rows.setdefault(k, []).append([int(abs(int(q) - e) <= tol) for q, e in zip(pred, ev[1:9])])
for (slow, win, how), r in sorted(rows.items()):
    r = np.array(r)
    print(f"{'slow' if slow else 'real'} {win:4s} {how:12s} n={len(r)} PCE {100 * r.mean():.1f}%  per event " + " ".join(f"{100 * x:.0f}" for x in r.mean(0)))
