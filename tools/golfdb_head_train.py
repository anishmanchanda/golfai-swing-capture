#!/usr/bin/env python3
"""The training half of tools/golfdb_head.py (Colab, GPU). See that file's docstring.

Decided before any test score was seen:
- Train on GolfDB splits 2-4, GolfDB's own windows. A validation fold (15% of those videos) is held out by video.
- Each variant is a small bidirectional GRU over the frames. Its loss asks for the right FRAME for each event
  (softmax over time, target spread 1 frame either side), which suits "pick one frame of a held pose".
- Variants differ only in inputs: image features; + motion; + motion and SwingNet's probabilities.
- The variant and its epoch are chosen by the validation fold's address + finish hit rate on real-time clips.
- PRIMARY test result: v6's middle six events with the chosen head's address and finish.
  SECOND result, also reported whatever it shows: the chosen head for all 8 events.
- Test clips are scored on GolfDB's window ("gdb") and on the rule's clips ("full", "low" = 8 fps pose); a clip the
  rule didn't find scores 0 of 8.
"""
import glob
import json
import sys
from pathlib import Path

import numpy as np
import torch
from torch import nn

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import held_prior, ordered_frames  # noqa: E402

VARIANTS = {"feat": (True, False, False), "feat+motion": (True, True, False), "feat+motion+probs": (True, True, True)}
import os
SMOKE = bool(os.environ.get("SMOKE"))  # a quick check of the code: few epochs, and the test clips are not scored
EPOCHS, SEED = (2 if SMOKE else 40), 0
DEV = "cuda" if torch.cuda.is_available() else "cpu"


def motion_feats(d):
    """Log motion relative to the clip's own still level, plus a 5-frame mean and the change since the last frame."""
    m = np.log(np.maximum(d, 1e-3) / max(np.percentile(d, 10), 1e-3))
    sm = np.convolve(np.pad(m, 2, mode="edge"), np.ones(5) / 5, mode="valid")
    return np.stack([m, sm, np.concatenate([[0], np.diff(m)])], axis=1).astype(np.float32)


def inputs(z, win):
    return dict(f=z[f"{win}_f"].astype(np.float32), m=motion_feats(z[f"{win}_d"]),
                p=np.concatenate([z[f"{win}_b"], z[f"{win}_t"]], axis=1).astype(np.float32))


class Head(nn.Module):
    def __init__(self, use):
        super().__init__()
        self.use = use
        self.drop = nn.Dropout(0.5)
        self.proj = nn.Linear(1280, 128)
        n = 128 * use[0] + 3 * use[1] + 18 * use[2]
        self.rnn = nn.GRU(n, 128, batch_first=True, bidirectional=True)
        self.out = nn.Linear(256, 8)

    def forward(self, f, m, p):
        parts = []
        if self.use[0]:
            parts.append(torch.relu(self.proj(self.drop(f))))
        if self.use[1]:
            parts.append(m)
        if self.use[2]:
            parts.append(torch.log(p + 1e-4) / 4)
        return self.out(self.rnn(torch.cat(parts, dim=-1))[0])  # frames x 8 scores


def correct(pred, ev, first, tol):
    return [int(abs(first + int(pr) - e) <= tol) for pr, e in zip(pred, ev[1:9])]


def tol_of(ev):
    return max(round((ev[6] - ev[1]) / 30), 1)


def head_probs(model, x):
    with torch.no_grad():
        s = model(*(torch.from_numpy(x[k])[None].to(DEV) for k in "fmp"))[0]
    return torch.softmax(s, dim=0).cpu().numpy()  # per event, a distribution over frames


def decode(clip, win, model, how):
    """Frame index (within the window) of each of the 8 events."""
    z = clip["z"]
    pb, pt = z[f"{win}_b"].astype(np.float64), z[f"{win}_t"].astype(np.float64)
    fps = float(z["fps"])
    if how == "swingnet":
        return pb[:, :8].argmax(axis=0)
    p = pb.copy()
    p[:, :3] = pt[:, :3]
    v6 = held_prior(p, ordered_frames(p[:, :8]), fps)
    if how == "v6":
        return v6
    hp = head_probs(model, inputs(z, win))
    if how == "head8":
        return ordered_frames(hp)
    best = v6.copy()  # "v6+head": v6's middle six, the head's address before toe-up and finish after mid-follow-through
    if best[1] > 0:
        best[0] = int(np.argmax(hp[:best[1], 0]))
    if best[6] + 1 < len(hp):
        best[7] = best[6] + 1 + int(np.argmax(hp[best[6] + 1:, 7]))
    return best


def score(clips, win, model, how, slow=0):
    rows = []
    for c in clips:
        z = c["z"]
        if int(z["slow"]) != slow:
            continue
        ev = [int(e) for e in z["events"]]
        if f"{win}_f" not in z:
            rows.append([0] * 8)
            continue
        rows.append(correct(decode(c, win, model, how), ev, int(z[f"{win}_first"]), tol_of(ev)))
    r = np.array(rows)
    return dict(n=len(r), pce=round(100 * float(r.mean()), 1), events=[round(100 * float(x)) for x in r.mean(axis=0)],
                addr_fin=round(100 * float(r[:, [0, 7]].mean()), 1))


def train(use, train_clips, val_clips, log):
    torch.manual_seed(SEED)
    rng = np.random.default_rng(SEED)
    model = Head(use).to(DEV)
    opt = torch.optim.Adam(model.parameters(), lr=1e-3, weight_decay=1e-4)
    best = (-1, None, None)
    for epoch in range(EPOCHS):
        model.train()
        for i in rng.permutation(len(train_clips)):
            c = train_clips[i]
            ev = c["ev"]
            n = len(c["x"]["f"])
            lab = [e - ev[0] for e in ev[1:9]]
            # A random window, as the phone's clip starts and ends at arbitrary points around the swing.
            lo = int(rng.integers(0, max(lab[0] - 2, 0) + 1))
            hi = int(rng.integers(min(lab[7] + 3, n), n + 1))
            x = [torch.from_numpy(c["x"][k][lo:hi])[None].to(DEV) for k in "fmp"]
            logp = torch.log_softmax(model(*x)[0], dim=0)  # over frames
            t = torch.arange(hi - lo, device=DEV)[:, None]
            target = torch.exp(-0.5 * ((t - torch.tensor(lab, device=DEV)[None] + lo) / 1.0) ** 2)
            target = target / target.sum(dim=0, keepdim=True)
            loss = -(target * logp).sum(dim=0).mean()
            opt.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
        model.eval()
        v = score(val_clips, "gdb", model, "v6+head")
        v8 = score(val_clips, "gdb", model, "head8")
        log.append(dict(epoch=epoch, val_addr_fin=v["addr_fin"], val_head8_pce=v8["pce"]))
        print(use, epoch, v["addr_fin"], v8["pce"], flush=True)
        if v["addr_fin"] > best[0]:
            best = (v["addr_fin"], {k: w.detach().clone() for k, w in model.state_dict().items()}, epoch)
    model.load_state_dict(best[1])
    return model.eval(), best[0], best[2]


def main(src, dst):
    clips = []
    for f in sorted(glob.glob(f"{src}/*.npz")):
        z = dict(np.load(f))
        if "gdb_f" not in z:
            continue
        clips.append(dict(z=z, ev=[int(e) for e in z["events"]], id=Path(f).stem))
    yt = {i: y for y, v in json.load(open(f"{src}/videos.json")).items() for i in v.get("ids", [])}
    clips = [c for c in clips if int(c["id"]) in yt]  # a video still being written has clips but no entry yet
    test = [c for c in clips if int(c["z"]["split"]) == 1]
    rest = [c for c in clips if int(c["z"]["split"]) != 1]
    vids = sorted({yt[int(c["id"])] for c in rest})
    val_vids = set(np.random.default_rng(0).permutation(vids)[:int(0.15 * len(vids))])
    val = [c for c in rest if yt[int(c["id"])] in val_vids]
    tr = [c for c in rest if yt[int(c["id"])] not in val_vids]
    for c in tr:
        c["x"] = inputs(c["z"], "gdb")
    out = dict(clips=dict(train=len(tr), val=len(val), test=len(test)), variants={}, val_baselines={
        h: score(val, "gdb", None, h) for h in ("swingnet", "v6")})
    print(out["clips"], out["val_baselines"], flush=True)
    models = {}
    for name, use in VARIANTS.items():
        log = []
        models[name], best, epoch = train(use, tr, val, log)
        out["variants"][name] = dict(val_addr_fin=best, epoch=epoch, val_v6_head=score(val, "gdb", models[name], "v6+head"),
                                     val_head8=score(val, "gdb", models[name], "head8"), log=log)
        json.dump(out, open(dst, "w"), indent=1)
    if SMOKE:
        print("SMOKE OK")
        return
    chosen = max(out["variants"], key=lambda k: out["variants"][k]["val_addr_fin"])
    out["chosen"] = chosen
    torch.save(models[chosen].state_dict(), "head_chosen.pth")
    out["test"] = {}
    for slow, sname in ((0, "real-time"), (1, "slow")):
        for win in ("gdb", "full", "low"):
            for how in ("swingnet", "v6", "v6+head", "head8"):
                out["test"][f"{sname} {win} {how}"] = score(test, win, models[chosen], how, slow)
    json.dump(out, open(dst, "w"), indent=1)
    print("CHOSEN", chosen)
    for k, v in out["test"].items():
        print(k, v, flush=True)
    print("DONE")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
