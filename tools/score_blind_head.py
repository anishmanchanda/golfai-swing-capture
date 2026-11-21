#!/usr/bin/env python3
"""Scores the GolfDB-trained sequence network (tools/golfdb_head_train.py) against the owner's blind marks.

  data/swingnet/venv/bin/python -I tools/score_blind_head.py

The 4 held-out range videos, 56 swings marked without seeing any proposal (labels/review/blind_new). The network was
trained on GolfDB only and has never seen these videos or the owner's marks, so this is a second, independent test.
SwingNet and v6 come from the cached probabilities of tools/score_blind_new.py, so their numbers are the 14 Nov ones.
One clip at a time on the Mac.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import EVENTS, MEAN, ROOT, STD, golfer_box, load_model, ordered_frames, read_frames, read_pose  # noqa: E402
from score_blind_new import CACHE, MARKS, picks  # noqa: E402

WEIGHTS = ROOT / "data/golfdb_head/head_chosen_full.pth"
OUT = ROOT / "data/golfdb_head/blind_new_head.npz"


def dump(swings):
    import torch
    from golfdb_head_train import VARIANTS, Head, head_probs, inputs
    chosen = json.loads((ROOT / "results/golfdb/head_out_full.json").read_text())["chosen"]
    head = Head(VARIANTS[chosen])
    head.load_state_dict(torch.load(WEIGHTS, map_location="cpu", weights_only=True))
    head.eval()
    base, tuned = load_model("cpu"), load_model("cpu", ROOT / "data/swingnet/swingnet_ft.pth")
    out = {}
    for v in sorted({s["video"] for s in swings}):
        folder = ROOT / "data/sessions" / v / "ipad_v4"
        by_id = {s["swing_id"]: s for s in json.loads((folder / "result.json").read_text())["swings"]}
        pose = read_pose(folder / "landmarks.csv")
        times = [p[0] for p in pose]
        for m in (m for m in swings if m["video"] == v):
            s = by_id[m["swing_id"]]
            # Scale 1: a clip is the source video's own encoded frames, so its width is the video's.
            f, fps = read_frames(folder / s["clip"], golfer_box(pose, times, s["start_ms"], s["end_ms"], 1.0))
            g = f.mean(axis=3, dtype=np.float32)
            d = np.abs(g[1:] - g[:-1]).mean(axis=(1, 2))
            feats, pb, pt = [], [], []
            with torch.no_grad():
                for k in range(0, len(f), 64):
                    x = torch.from_numpy((f[k:k + 64] / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
                    ft = base.cnn(x).mean(3).mean(2)
                    feats.append(ft.numpy())
                    for mod, o in ((base, pb), (tuned, pt)):
                        o.append(torch.softmax(mod.lin(mod.rnn(ft[None])[0])[0], dim=1).numpy())
            # float16 and back, as the extraction saved the features the network was trained on
            z = {"x_f": np.concatenate(feats).astype(np.float16), "x_b": np.concatenate(pb).astype(np.float16),
                 "x_t": np.concatenate(pt).astype(np.float16), "x_d": np.concatenate([[d[0]], d]).astype(np.float32)}
            key = f"{v}_{m['swing_id']}"
            out[f"hp_{key}"] = head_probs(head, inputs(z, "x"))
            print(key, len(f), flush=True)
    np.savez_compressed(OUT, **out)


def main():
    acc = [m for m in json.loads(MARKS.read_text())["swings"] if m["status"] == "accepted"]
    if not OUT.exists():
        dump(acc)
    z, h = np.load(CACHE), np.load(OUT)
    errs = {}
    for m in acc:
        key = f"{m['video']}_{m['swing_id']}"
        fps, start, p = picks(z, key)
        hp = h[f"hp_{key}"]
        v6 = p["v6"]
        mixed = np.array(v6).copy()  # v6's middle six with the network's address and finish, as scored on GolfDB
        if mixed[1] > 0:
            mixed[0] = int(np.argmax(hp[:mixed[1], 0]))
        if mixed[6] + 1 < len(hp):
            mixed[7] = mixed[6] + 1 + int(np.argmax(hp[mixed[6] + 1:, 7]))
        methods = {"swingnet": p["swingnet"], "v6": v6, "v6+head": mixed, "head8": ordered_frames(hp)}
        for meth, best in methods.items():
            for e, name in enumerate(EVENTS):
                if m["events_ms"].get(name) is not None:
                    ms = start + best[e] * 1000 / fps - m["events_ms"][name]
                    errs[(meth, m["video"], m["swing_id"], name)] = (abs(ms) * fps / 1000, ms)
    print(f"{len(acc)} swings. Within 2 frames / count, median |error| ms, median signed ms (+ = proposal later)\n")
    for title, keep in (("all 4 videos", lambda v: True), ("without adam22 (backlit)", lambda v: v != "adam22")):
        print(f"== {title} ==")
        totals = {}
        for name in EVENTS:
            row = []
            for meth in ("swingnet", "v6", "v6+head", "head8"):
                xs = [x for k, x in errs.items() if k[0] == meth and k[3] == name and keep(k[1])]
                f, s = np.array([x[0] for x in xs]), np.array([x[1] for x in xs])
                totals[meth] = totals.get(meth, np.zeros(2)) + [(f <= 2).sum(), len(f)]
                row.append(f"{meth} {int((f <= 2).sum()):2d}/{len(f)} {np.median(np.abs(s)):4.0f} {np.median(s):+5.0f}")
            print(f"  {name:19s} " + " | ".join(row))
        print("  all 8 events        " + " | ".join(f"{k} {int(a)}/{int(b)} ({100 * a / b:.1f}%)" for k, (a, b) in totals.items()) + "\n")
    for a, b in (("head8", "v6"), ("v6+head", "v6")):
        for names in (("address",), ("finish",), ("top",)):
            x = {k[1:]: v[0] for k, v in errs.items() if k[0] == a and k[3] in names}
            y = {k[1:]: v[0] for k, v in errs.items() if k[0] == b and k[3] in names}
            d = [int(np.sign(y[k] - x[k])) for k in x]
            print(f"{a} vs {b} on {names[0]}: closer {d.count(1)}, tie {d.count(0)}, worse {d.count(-1)}")


if __name__ == "__main__":
    main()
