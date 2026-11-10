#!/usr/bin/env python3
"""Retrains SwingNet's sequence layers (LSTM + output) on our human-reviewed event labels and tests it fairly.

  data/swingnet/venv/bin/python -I tools/swingnet_finetune.py cv      # leave-one-video-out test, prints the table
  data/swingnet/venv/bin/python -I tools/swingnet_finetune.py cv-ai   # same, also training on Claude's labels (ai_reviewed.json)
  data/swingnet/venv/bin/python -I tools/swingnet_finetune.py train   # train on everything, save data/swingnet/swingnet_ft.pth

Labels: labels/review/events/<video>.reviewed.json. "accepted" swings give event frames, "no_swing" clips teach
"no event"; unsure and pending are left out. The image layers stay frozen, so frame features are computed once
(plus a mirrored copy for left/right-handed balance) and cached in data/swingnet/cache/.
SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb); a model trained from it carries the same licence.
"""
import copy
import json
import sys
from pathlib import Path

import cv2
import numpy as np
import torch
from torch import nn

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import EVENTS, MEAN, STD, ROOT, golfer_box, load_model, ordered_frames, read_frames, read_pose

VIDEOS = ["lefty16", "ref09", "korda24", "hcp15", "pro27", "rory40", "raw44"]
CACHE = ROOT / "data/swingnet/cache"
NO_EVENT = 8
SEQ = 64  # same window as the original training and as swingnet_propose's inference
SPLIT = None  # experiment 5b: retrain MobileNetV2 blocks from this index on (with the LSTM); features are cached just before it
WHOLE = False  # experiment 5a: run each clip through the LSTM in one pass (train and inference) instead of 64-frame chunks
DEVICE = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"


def clips(ai=False):
    """(video, swing dict) for every labelled clip we can learn from. ai=True adds Claude's labels, marked s["ai"]."""
    out = []
    for v in VIDEOS:
        for s in json.loads((ROOT / f"labels/review/events/{v}.reviewed.json").read_text())["swings"]:
            if s["status"] in ("accepted", "no_swing"):
                out.append((v, s))
        path = ROOT / f"labels/review/events/{v}.ai_reviewed.json"
        if ai and path.exists():
            for s in json.loads(path.read_text())["swings"]:
                if s["status"] in ("accepted", "no_swing"):
                    out.append((v, dict(s, ai=True)))
    return out


def crops(v, swing_id, _pose={}):
    """The 160x160 frames SwingNet sees, cached so training can run without the videos (e.g. on Colab)."""
    path = CACHE / f"{v}_{swing_id}.npz"
    if not path.exists():
        folder = ROOT / f"data/sessions/{v}/ipad_v4"
        if v not in _pose:
            pose = read_pose(folder / "landmarks.csv")
            width_file = folder / "full_width.txt"  # lets Colab cut crops from the clips without the full video
            if not width_file.exists():
                width_file.write_text(str(cv2.VideoCapture(str(ROOT / f"data/sessions/{v}/video.mp4")).get(cv2.CAP_PROP_FRAME_WIDTH)))
            _pose[v] = (json.loads((folder / "result.json").read_text()), pose, [p[0] for p in pose], float(width_file.read_text()))
        result, pose, times, full_width = _pose[v]
        s = next(s for s in result["swings"] if s["swing_id"] == swing_id)
        cap = cv2.VideoCapture(str(folder / s["clip"]))
        scale = cap.get(cv2.CAP_PROP_FRAME_WIDTH) / full_width
        cap.release()
        frames, fps = read_frames(folder / s["clip"], golfer_box(pose, times, s["start_ms"], s["end_ms"], scale))
        np.savez(path, frames=frames, fps=fps, start_ms=s["start_ms"])
    z = np.load(path)
    return z["frames"], float(z["fps"]), float(z["start_ms"])


def features(model, v, swing_id):
    """Frozen CNN features (frames x 1280) for the clip and its mirror image, with fps and clip start time.
    With SPLIT set, the cached features are the activations just before block SPLIT (frames x C x 5 x 5) instead."""
    path = CACHE / (f"feat_{v}_{swing_id}.npz" if SPLIT is None else f"mid{SPLIT}_{v}_{swing_id}.npz")
    if not path.exists():
        frames, fps, start_ms = crops(v, swing_id)
        feats = []
        for imgs in (frames, frames[:, :, ::-1]):
            x = torch.from_numpy((imgs / 255.0 - MEAN) / STD).float().permute(0, 3, 1, 2)
            with torch.no_grad():
                cnn = model.cnn if SPLIT is None else model.cnn[:SPLIT]
                pool = (lambda a: a.mean(3).mean(2)) if SPLIT is None else (lambda a: a)
                feats.append(torch.cat([pool(cnn(x[i:i + 128].to(DEVICE))).cpu() for i in range(0, len(x), 128)]).numpy())
        np.savez(path, orig=feats[0], flip=feats[1], fps=fps, start_ms=start_ms)  # float32: held poses have flat curves
    z = np.load(path)
    return z["orig"], z["flip"], float(z["fps"]), float(z["start_ms"])


def frame_labels(s, n, fps, start_ms):
    y = np.full(n, NO_EVENT)
    if s["status"] == "accepted":
        for e, name in enumerate(EVENTS):
            ms = s["events_ms"][name]
            if ms is not None:  # "didn't happen" leaves every frame as no-event
                y[min(n - 1, max(0, round((ms - start_ms) * fps / 1000)))] = e
    return y


class Head(nn.Module):
    """SwingNet's sequence part, started from its GolfDB weights."""
    def __init__(self, base):
        super().__init__()
        self.tail = copy.deepcopy(base.cnn[SPLIT:]) if SPLIT is not None else None  # 5b: trainable last CNN blocks
        self.rnn = nn.LSTM(1280, 256, 1, batch_first=True, bidirectional=True)
        self.lin = nn.Linear(512, 9)
        self.rnn.load_state_dict(base.rnn.state_dict())
        self.lin.load_state_dict(base.lin.state_dict())

    def forward(self, f):
        if self.tail is not None:  # f: (n, t, C, 5, 5) activations before block SPLIT
            n, t = f.shape[:2]
            f = self.tail(f.reshape(n * t, *f.shape[2:])).mean(3).mean(2).reshape(n, t, -1)
        return self.lin(self.rnn(f)[0])


def probs(head, f):
    """Per-frame softmax, in 64-frame chunks exactly as swingnet_propose runs inference."""
    head.eval()
    with torch.no_grad():
        if WHOLE:
            return torch.softmax(head(torch.from_numpy(f)[None].to(DEVICE))[0], 1).cpu().numpy()
        return np.concatenate([torch.softmax(head(torch.from_numpy(f[i:i + SEQ])[None].to(DEVICE))[0], 1).cpu().numpy() for i in range(0, len(f), SEQ)])


def train(base, data, steps=1500, seed=0):
    torch.manual_seed(seed)
    rng = np.random.default_rng(seed)
    head = Head(base).to(DEVICE)
    groups = [{"params": list(head.rnn.parameters()) + list(head.lin.parameters()), "lr": 1e-4}]
    if head.tail is not None:
        groups.append({"params": head.tail.parameters(), "lr": 1e-5})  # lower rate so the GolfDB image features aren't wrecked
    opt = torch.optim.Adam(groups)
    weight = torch.tensor([1 / 8] * 8 + [1 / 35], device=DEVICE)  # GolfDB's class weights
    for _ in range(steps):
        head.train()
        if WHOLE:  # whole clips differ in length, so one clip per pass and average the 16 losses
            opt.zero_grad()
            for k in rng.integers(len(data), size=16):
                orig, flip, y = data[k]
                f = flip if rng.random() < 0.5 else orig
                logits = head(torch.from_numpy(f)[None].to(DEVICE))[0]
                (nn.functional.cross_entropy(logits, torch.from_numpy(y).long().to(DEVICE), weight=weight) / 16).backward()
            opt.step()
            continue
        fs, ys = [], []
        for k in rng.integers(len(data), size=16):
            orig, flip, y = data[k]
            f = flip if rng.random() < 0.5 else orig
            start = rng.integers(max(1, len(f) - SEQ + 1))
            seg, lab = f[start:start + SEQ], y[start:start + SEQ]
            if len(seg) < SEQ:  # short clip: pad as no-event
                seg = np.pad(seg, ((0, SEQ - len(seg)),) + ((0, 0),) * (seg.ndim - 1))
                lab = np.pad(lab, (0, SEQ - len(lab)), constant_values=NO_EVENT)
            fs.append(seg)
            ys.append(lab)
        logits = head(torch.from_numpy(np.stack(fs)).to(DEVICE))
        loss = nn.functional.cross_entropy(logits.reshape(-1, 9), torch.from_numpy(np.stack(ys)).long().reshape(-1).to(DEVICE), weight=weight)
        opt.zero_grad()
        loss.backward()
        opt.step()
    return head


def load_all(base, ai=False):
    out = []
    for v, s in clips(ai):
        orig, flip, fps, start = features(base, v, s["swing_id"])
        out.append((v, s, orig, flip, frame_labels(s, len(orig), fps, start), fps, start))
    return out


def score(p):
    """Event frames in order, and clip confidence: mean of the six middle events (address and finish are held poses)."""
    best = ordered_frames(p[:, :8])
    return best, float(np.mean(p[best[1:7], range(1, 7)]))


TUNED_EVENTS = 3  # hybrid: the tuned model for address, toe-up, mid-backswing (where it won on 10 Nov); SwingNet for the rest


def hybrid(p_tuned, p_base):
    """Chosen after seeing the 10 Nov results, so its numbers are optimistic until checked on new videos."""
    p = p_base.copy()
    p[:, :TUNED_EVENTS] = p_tuned[:, :TUNED_EVENTS]
    return p


SEEDS = (0,)  # tuned models per held-out video; their probabilities are averaged


def cv(ai=False):
    """Leave-one-video-out. With ai=True, Claude's labels join training; the held-out video's are left out too, and scoring is on human labels only."""
    base = load_model(DEVICE)
    base_head = Head(base).to(DEVICE)
    everything = load_all(base, ai)
    methods = ("swingnet", "tuned", "hybrid", "average")  # average: mean of the two models' per-frame probabilities, no split chosen by hand
    hit = {m: {e: [0, 0] for e in EVENTS} for m in methods}
    moved = {m: {e: [0, 0] for e in EVENTS} for m in methods}  # events the reviewer moved by more than 2 frames
    same = {e: [0, 0] for e in EVENTS}  # baseline frame == the original proposal; checks the baseline really is SwingNet
    scores = {m: {"accepted": [], "no_swing": []} for m in methods}
    for held in VIDEOS:
        heads = [train(base, [(o, f, y) for v, s, o, f, y, _, _ in everything if v != held], seed=k) for k in SEEDS]
        for v, s, orig, _, _, fps, start in (c for c in everything if c[0] == held and not c[1].get("ai")):
            pb, pt = probs(base_head, orig), np.mean([probs(h, orig) for h in heads], 0)
            for name, p in (("swingnet", pb), ("tuned", pt), ("hybrid", hybrid(pt, pb)), ("average", (pt + pb) / 2)):
                best, sc = score(p)
                scores[name][s["status"]].append(sc)
                if s["status"] != "accepted":
                    continue
                for e, ev in enumerate(EVENTS):
                    ms = s["events_ms"][ev]
                    if ms is None:
                        continue
                    ok = abs(int(best[e]) - round((ms - start) * fps / 1000)) <= 2
                    hit[name][ev][0] += ok
                    hit[name][ev][1] += 1
                    if abs(s["proposed_ms"][ev] - ms) > 2000 / fps:
                        moved[name][ev][0] += ok
                        moved[name][ev][1] += 1
                    if name == "swingnet":
                        same[ev][0] += int(best[e]) == round((s["proposed_ms"][ev] - start) * fps / 1000)
                        same[ev][1] += 1
        print(f"tested on {held}", flush=True)
    print("\nBaseline frame equals the original proposal: " + ", ".join(f"{e} {a}/{b}" for e, (a, b) in same.items()))
    print("\nWithin 2 frames of the reviewed label, each video tested by a model that never saw it.")
    print("'all' mostly measures agreement with SwingNet (unmoved labels are its picks); 'moved' is the independent test.")
    print(f"{'event':20s}" + "".join(f"{'all: ' + m:>14s}" for m in methods) + "".join(f"{'moved: ' + m:>16s}" for m in methods))
    for ev in EVENTS + ["total"]:
        cell = lambda d: [sum(d[e][i] for e in EVENTS) for i in (0, 1)] if ev == "total" else d[ev]
        print(f"{ev:20s}" + "".join(f"{'%d/%d' % tuple(cell(hit[m])):>14s}" for m in methods)
              + "".join(f"{'%d/%d' % tuple(cell(moved[m])):>16s}" for m in methods))
    for m in scores:
        acc, ns = np.array(scores[m]["accepted"]), np.array(scores[m]["no_swing"])
        print(f"{m}: clip score median accepted {np.median(acc):.2f}, no-swing {np.median(ns):.2f}; "
              + "; ".join(f"<{t}: rejects {(ns < t).sum()}/{len(ns)} no-swing, {(acc < t).sum()}/{len(acc)} swings" for t in (0.05, 0.1, 0.2)))


def main():
    if sys.argv[1:] == ["cv"]:
        cv()
    elif sys.argv[1:] == ["cv-ai"]:
        cv(ai=True)
    elif sys.argv[1:2] in (["cv-cnn"], ["cv-ai-cnn"]):
        global SPLIT
        SPLIT = int(sys.argv[2]) if len(sys.argv) > 2 else 15
        print(f"experiment 5b: MobileNetV2 blocks {SPLIT}+ retrained with the LSTM (lr 1e-5 / 1e-4)")
        cv(ai="ai" in sys.argv[1])
    elif sys.argv[1:] in (["cv-whole"], ["cv-ai-whole"]):
        global WHOLE
        WHOLE = True
        print("experiment 5a: whole-clip LSTM pass (SwingNet baseline column also uses the whole-clip pass)")
        cv(ai="ai" in sys.argv[1])
    elif sys.argv[1:] == ["cv-seeds"]:
        global SEEDS
        SEEDS = (0, 1, 2)
        print("experiment 7: 3 tuned seeds averaged, plus the tuned/SwingNet probability average")
        cv()
    elif sys.argv[1:] == ["train"]:
        base = load_model(DEVICE)
        head = train(base, [(o, f, y) for _, _, o, f, y, _, _ in load_all(base)])
        torch.save({"rnn": head.rnn.state_dict(), "lin": head.lin.state_dict(), "labels": "labels/review/events, accepted + no_swing"},
                   ROOT / "data/swingnet/swingnet_ft.pth")
        print("saved data/swingnet/swingnet_ft.pth")
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
