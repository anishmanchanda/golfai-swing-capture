#!/usr/bin/env python3
"""Writes SwingNet's sequence layers (LSTM + output; SwingNet's and our fine-tuned ones) for the phone, plus a test fixture.

  data/swingnet/venv/bin/python -I tools/swingnet_export.py     -> data/swingnet/phone/{swingnet_seq.bin, fixture_*}

swingnet_seq.bin is little-endian float32, read by shared/.../SwingNetEvents.kt. For SwingNet then the fine-tune:
forward LSTM (weight_ih 1024x1280, weight_hh 1024x256, bias_ih + bias_hh 1024), reverse LSTM (same), output layer
(weight 9x512, bias 9). The image layers are swingnet_cnn.tflite, converted on Colab with litert-torch.
The fixture is one real clip's cached image features with PyTorch's probabilities and v6 frames for the Kotlin test.
SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb); files made from it carry the same licence.
"""
import sys
from pathlib import Path

import numpy as np
import torch

sys.path.insert(0, str(Path(__file__).resolve().parent))
from swingnet_propose import ROOT, held_prior, load_model, ordered_frames

OUT = ROOT / "data/swingnet/phone"
OUT.mkdir(exist_ok=True)
base, tuned = load_model("cpu"), load_model("cpu", ROOT / "data/swingnet/swingnet_ft.pth")
parts = []
for m in (base, tuned):
    sd = m.rnn.state_dict()
    for suffix in ("", "_reverse"):
        parts += [sd[f"weight_ih_l0{suffix}"], sd[f"weight_hh_l0{suffix}"], sd[f"bias_ih_l0{suffix}"] + sd[f"bias_hh_l0{suffix}"]]
    parts += [m.lin.weight, m.lin.bias]
np.concatenate([p.detach().numpy().astype("<f4").ravel() for p in parts]).tofile(OUT / "swingnet_seq.bin")

z = np.load(ROOT / "data/swingnet/cache/feat_hcp15_1.npz")
feats, fps = z["orig"], float(z["fps"])
feats.astype("<f4").tofile(OUT / "fixture_feats.bin")
pb, pt = [], []
with torch.no_grad():
    for i in range(0, len(feats), 64):  # 64-frame chunks, as swingnet_propose.both_probs
        f = torch.from_numpy(feats[i:i + 64])[None]
        for m, o in ((base, pb), (tuned, pt)):
            o.append(torch.softmax(m.lin(m.rnn(f)[0])[0], dim=1).numpy())
pb, pt = np.concatenate(pb), np.concatenate(pt)
probs = pb.copy()
probs[:, :3] = pt[:, :3]
best = held_prior(probs, ordered_frames(probs[:, :8]), fps)
with open(OUT / "fixture_expected.txt", "w") as f:
    f.write(f"{fps}\n" + " ".join(str(int(b)) for b in best) + "\n")
    for a, b in zip(pb, pt):
        f.write(" ".join(f"{v:.7g}" for v in list(a) + list(b)) + "\n")
# One random image through the image layers, to check a converted copy (LiteRT, Core ML) against PyTorch.
torch.manual_seed(0)
image = torch.randn(1, 3, 160, 160)
image.numpy().astype("<f4").tofile(OUT / "fixture_image.bin")
with torch.no_grad():
    base.cnn(image).mean(3).mean(2).numpy().astype("<f4").tofile(OUT / "fixture_features.bin")
print(len(feats), "frames at", fps, "fps; v6 frames", best, "; bytes", (OUT / "swingnet_seq.bin").stat().st_size)
