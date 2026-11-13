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
POSE = 0  # experiment 9: this many pose numbers per frame join the image features as LSTM inputs (8 when on)
STEPS = None  # experiment 11: also score the model at these training steps, e.g. (250, 500, 1000); reported, not selected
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


def pose_feats(v, swing_id, n, fps, start_ms, _rows={}):
    """(frames x 8) for the clip and its mirror: both wrists relative to the hips in torso lengths, and their change per frame x10.
    From the iPad run's landmarks.csv, interpolated to the clip's frame times; zeros when the clip has no pose. Cached, so Colab needs no CSV."""
    path = CACHE / f"pose_{v}_{swing_id}.npz"
    if not path.exists():
        if v not in _rows:
            lines = (l for l in open(ROOT / f"data/sessions/{v}/ipad_v4/landmarks.csv") if l[0].isdigit() and ",," not in l and not l.rstrip().endswith(","))
            _rows[v] = np.array([[float(x) for x in l.split(",")] for l in lines])
        r = _rows[v]
        t = start_ms + np.arange(n) * 1000 / fps
        r = r[(r[:, 0] >= t[0] - 500) & (r[:, 0] <= t[-1] + 500)]
        pos = np.zeros((n, 4), np.float32)
        if len(r) > 1:
            hips = (r[:, 9:11] + r[:, 11:13]) / 2
            torso = np.linalg.norm((r[:, 5:7] + r[:, 7:9]) / 2 - hips, axis=1, keepdims=True) + 1e-6
            rel = np.hstack([(r[:, 1:3] - hips) / torso, (r[:, 3:5] - hips) / torso])
            pos = np.stack([np.interp(t, r[:, 0], rel[:, k]) for k in range(4)], 1).astype(np.float32)
        mirror = pos[:, [2, 3, 0, 1]] * np.array([-1, 1, -1, 1], np.float32)  # flip x, swap left and right wrists
        both = [np.hstack([q, 10 * np.gradient(q, axis=0)]).astype(np.float32) for q in (pos, mirror)]
        np.savez(path, orig=both[0], flip=both[1])
    z = np.load(path)
    return z["orig"], z["flip"]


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
        self.rnn = nn.LSTM(1280 + POSE, 256, 1, batch_first=True, bidirectional=True)
        self.lin = nn.Linear(512, 9)
        # pose inputs start with zero weights, so before training the output is exactly SwingNet's
        self.rnn.load_state_dict({k: torch.cat([w, w.new_zeros(len(w), POSE)], 1) if "weight_ih_l0" in k else w for k, w in base.rnn.state_dict().items()})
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
    snaps = {}
    for step in range(steps):
        if STEPS and step in STEPS:
            snaps[step] = copy.deepcopy(head)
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
    head.snaps = snaps
    return head


def load_all(base, ai=False):
    out = []
    for v, s in clips(ai):
        orig, flip, fps, start = features(base, v, s["swing_id"])
        if POSE:
            po, pf = pose_feats(v, s["swing_id"], len(orig), fps, start)
            orig, flip = np.hstack([orig, po]), np.hstack([flip, pf])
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


HELD = ("address", "finish")  # held poses: a pick can be right without being within 2 frames of the label


def quiet(f, a, b):
    """True when the picture barely changed between frames a and b: every step's image-feature change is under half the clip's median.
    ponytail: image features, not pose, and one cut-off fixed before any result was seen; use pose landmarks if this decides anything."""
    if f.ndim != 2:
        return False
    m = np.linalg.norm(np.diff(f, axis=0), axis=1)
    lo, hi = sorted((a, b))
    return bool((m[lo:hi] < 0.5 * np.median(m)).all())


SEEDS = (0,)  # tuned models per held-out video; their probabilities are averaged


def cv(ai=False):
    """Leave-one-video-out. With ai=True, Claude's labels join training; the held-out video's are left out too, and scoring is on human labels only."""
    base = load_model(DEVICE)
    base_head = Head(base).to(DEVICE)
    everything = load_all(base, ai)
    methods = ("swingnet", "tuned", "hybrid", "average") + tuple(f"at{k}" for k in STEPS or ())  # average: mean of the two models' per-frame probabilities, no split chosen by hand
    hit = {m: {e: [0, 0] for e in EVENTS} for m in methods}
    moved = {m: {e: [0, 0] for e in EVENTS} for m in methods}  # events the reviewer moved by more than 2 frames
    same = {e: [0, 0] for e in EVENTS}  # baseline frame == the original proposal; checks the baseline really is SwingNet
    scores = {m: {"accepted": [], "no_swing": []} for m in methods}
    off = {m: {e: [] for e in HELD} for m in methods}  # (pick - label in frames, picture still between them)
    for held in VIDEOS:
        heads = [train(base, [(o, f, y) for v, s, o, f, y, _, _ in everything if v != held], seed=k) for k in SEEDS]
        for v, s, orig, _, _, fps, start in (c for c in everything if c[0] == held and not c[1].get("ai")):
            pb, pt = probs(base_head, orig), np.mean([probs(h, orig) for h in heads], 0)
            early = tuple((f"at{k}", probs(h, orig)) for k, h in heads[0].snaps.items())
            for name, p in (("swingnet", pb), ("tuned", pt), ("hybrid", hybrid(pt, pb)), ("average", (pt + pb) / 2)) + early:
                best, sc = score(p)
                scores[name][s["status"]].append(sc)
                if s["status"] != "accepted":
                    continue
                for e, ev in enumerate(EVENTS):
                    ms = s["events_ms"][ev]
                    if ms is None:
                        continue
                    lab = round((ms - start) * fps / 1000)
                    ok = abs(int(best[e]) - lab) <= 2
                    if ev in HELD:
                        off[name][ev].append((int(best[e]) - lab, quiet(orig, int(best[e]), lab)))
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
    print("\nHeld poses, a looser test (this changes the test, not the model). 'still' = the picture barely changed between pick and label.")
    for ev in HELD:
        for m in methods:
            d, q = np.array([x[0] for x in off[m][ev]]), np.array([x[1] for x in off[m][ev]])
            print(f"{ev:8s} {m:9s} pick-label median {np.median(d):+.0f} frames (quartiles {np.percentile(d, 25):+.0f}, {np.percentile(d, 75):+.0f}); "
                  + ", ".join(f"within {t}: {(abs(d) <= t).sum()}" for t in (2, 5, 10)) + f"; within 2 or still: {((abs(d) <= 2) | q).sum()}; of {len(d)}")
    for m in scores:
        acc, ns = np.array(scores[m]["accepted"]), np.array(scores[m]["no_swing"])
        print(f"{m}: clip score median accepted {np.median(acc):.2f}, no-swing {np.median(ns):.2f}; "
              + "; ".join(f"<{t}: rejects {(ns < t).sum()}/{len(ns)} no-swing, {(acc < t).sum()}/{len(acc)} swings" for t in (0.05, 0.1, 0.2)))


def blind():
    """Step 10: score each video's blind-marked swings (marked with no proposal shown) with a model trained on the other 6 videos' human labels.
    Only "accepted" marks count; pending ones (left on purpose) are skipped. A no_swing mark only counts in the clip-score line."""
    marks = json.loads((ROOT / "labels/review/blind/blind_marks.json").read_text())["swings"]
    base = load_model(DEVICE)
    base_head = Head(base).to(DEVICE)
    everything = load_all(base)
    methods = ("swingnet", "tuned", "hybrid")
    err = {m: {e: [] for e in EVENTS} for m in methods}  # (frames off, ms off)
    wins = {e: [0, 0, 0] for e in EVENTS}  # hybrid closer, tie, SwingNet closer
    same, neg = [0, 0], []
    for held in VIDEOS:
        mine = [s for s in marks if s["video"] == held and s["status"] in ("accepted", "no_swing")]
        if not mine:
            continue
        head = train(base, [(o, f, y) for v, s, o, f, y, _, _ in everything if v != held])
        props = {s["swing_id"]: s for s in json.loads((ROOT / f"data/sessions/{held}/ipad_v4/swingnet.json").read_text())["swings"]}
        for s in mine:
            orig, _, fps, start = features(base, held, s["swing_id"])
            pb, pt = probs(base_head, orig), probs(head, orig)
            picks = {m: score(p) for m, p in (("swingnet", pb), ("tuned", pt), ("hybrid", hybrid(pt, pb)))}
            if s["status"] == "no_swing":
                neg.append((held, s["swing_id"], {m: round(c, 3) for m, (_, c) in picks.items()}))
                continue
            for e, ev in enumerate(EVENTS):
                ms = s["events_ms"][ev]
                if ms is None:
                    continue
                lab = (ms - start) * fps / 1000  # the mark, in frames (not rounded)
                for m, (best, _) in picks.items():
                    err[m][ev].append((abs(int(best[e]) - lab), abs(start + int(best[e]) * 1000 / fps - ms)))
                h, b = abs(int(picks["hybrid"][0][e]) - lab), abs(int(picks["swingnet"][0][e]) - lab)
                wins[ev][0 if h < b else 1 if h == b else 2] += 1
                pms = props[s["swing_id"]]["events_ms"][ev]
                same[0] += pms is not None and int(picks["swingnet"][0][e]) == round((pms - start) * fps / 1000)
                same[1] += 1
        print(f"tested on {held}: {sum(s['status'] == 'accepted' for s in mine)} swings", flush=True)
    print(f"\nBaseline frame equals swingnet.json's proposal: {same[0]}/{same[1]} events")
    print("\nBlind marks, each video tested by a model that never saw it. Hits within 2 / 5 frames, and median error in ms.")
    print(f"{'event':20s}" + "".join(f"{m:>26s}" for m in methods) + f"{'hybrid closer / tie / SwingNet closer':>40s}")
    for ev in EVENTS + ["total"]:
        cells = []
        for m in methods:
            d = [x for e in EVENTS for x in err[m][e]] if ev == "total" else err[m][ev]
            f, ms = np.array([x[0] for x in d]), np.array([x[1] for x in d])
            cells.append(f"{(f <= 2).sum()}/{len(f)}, {(f <= 5).sum()}/{len(f)}, {np.median(ms):.0f} ms")
        w = [sum(wins[e][i] for e in EVENTS) for i in range(3)] if ev == "total" else wins[ev]
        print(f"{ev:20s}" + "".join(f"{c:>26s}" for c in cells) + f"{'%d / %d / %d' % tuple(w):>40s}")
    print("\nno-swing marks, clip score per model:", neg)


def dump():
    """Third round: per-frame probabilities (frames x 9) from SwingNet and from the tuned model, for every human-labelled clip
    and every blind clip, each from a model that never saw that clip's video. Written to probs.npz so decoding can be tried locally."""
    blind = json.loads((ROOT / "data/blind/blind.json").read_text())["swings"]
    base = load_model(DEVICE)
    base_head = Head(base).to(DEVICE)
    everything = load_all(base)
    out = {}
    for held in VIDEOS:
        head = train(base, [(o, f, y) for v, s, o, f, y, _, _ in everything if v != held])
        ids = {s["swing_id"] for v, s, *_ in everything if v == held} | {s["swing_id"] for s in blind if s["video"] == held}
        for i in sorted(ids):
            orig, _, fps, start = features(base, held, i)
            out[f"sn_{held}_{i}"] = probs(base_head, orig)
            out[f"ft_{held}_{i}"] = probs(head, orig)
        print(f"dumped {held}: {len(ids)} clips", flush=True)
    np.savez_compressed(ROOT / "probs.npz", **out)
    print("saved", len(out))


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
    elif sys.argv[1:] == ["dump"]:
        dump()
    elif sys.argv[1:] == ["cv-blind"]:
        blind()
    elif sys.argv[1:] == ["cv-steps"]:
        global STEPS
        STEPS = (100, 250, 500, 1000)
        print("experiment 11: the tuned model scored part-way through training (atN = after N of 1500 steps)")
        cv()
    elif sys.argv[1:] == ["cv-pose"]:
        global POSE
        POSE = 8
        print("experiment 9: wrist positions and speeds from pose join the image features as LSTM inputs")
        cv()
    elif sys.argv[1:] == ["pose-cache"]:  # light: writes pose_*.npz from the feature caches' frame counts, no model
        for v, s in clips():
            z = np.load(CACHE / f"feat_{v}_{s['swing_id']}.npz")
            pose_feats(v, s["swing_id"], len(z["orig"]), float(z["fps"]), float(z["start_ms"]))
        print("pose cached")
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
