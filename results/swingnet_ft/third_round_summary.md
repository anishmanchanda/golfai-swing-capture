# Third round: address and finish (13 Nov, branch `events-v6`)

**Result:** address is better on both independent label sets. Finish is unchanged, on purpose.

| Leave-one-video-out | current hybrid | v6 |
|---|---|---|
| Address, your 18 blind swings, within 2 frames | 9/18, 74 ms | **11/18, 67 ms** (closer 10, tie 5, worse 3) |
| Address, 40 addresses you moved in review | 14/40, 120 ms | **22/40, 80 ms** (closer 21, tie 11, worse 8) |
| Finish | SwingNet's | SwingNet's (unchanged) |

**What v6 is:** the hybrid, with address re-picked by a learned timing prior. The prior combines the model's probability with how long address usually sits before toe-up: about 490 ms, learned from your labels. It's a soft pull, not a fixed offset.

**How to run it:** `data/swingnet/venv/bin/python -I tools/swingnet_propose.py <video> ipad_v4 --v6` writes `swingnet_v6.json`. `swingnet.json` and `swing-rule-v5` are untouched.

**Why finish is unchanged:**
1. The finish version of the prior turned into a near-fixed offset: 412 of 489 clips landed at mid-follow-through + 480 ms. That's your "+22 frames" worry with a learned number.
2. Its weight was unstable across the test folds, so the finish gain (126 → 90 ms median) is noise.
3. **The finish target needs your decision.** The spec (GolfDB) says finish is "just before the golfer relaxes the final pose", the end of the hold. My blind-marking instructions told you "the first frame of the held end pose", the start. Your blind finishes follow my wording, and that's where "SwingNet is late" comes from.

**Tried and dropped:**
- Hands-still from pose: about 20 Hz and noisy.
- Plateau start: helped blind address only.
- Probability-weighted mean.
- Fixed shift.
- Prior plus hands-still.

All raw numbers are in `results/swingnet_ft/out_decode.txt` and `docs/archive/OVERNIGHT_PROGRESS.md`.

**Needs you:**
1. **Finish: start of the hold or end of the hold?** If start, the finish prior comes back with a properly validated weight.
2. **Merge `events-v6`?** Only proposals changed; nothing on the phone did.
3. **Two blind addresses are at frame 0** (hcp15 #20, pro27 #26). The true address is before the clip starts, so only a longer pre-roll can fix them. That's a settings change I didn't make.
