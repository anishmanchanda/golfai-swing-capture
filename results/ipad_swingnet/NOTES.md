# SwingNet on the iPad: first run (15 Nov)

One run of `ye40` (40 min, 30 fps) through the iPad Air 4 app built from branch `results/swingnet-phone` with the SwingNet files, at normal speed. **Measured**, one run, one video. It was a Debug build, and the iPad was charging, so there is no battery number.

**What ran:** after each clip was saved, the app ran SwingNet v6 on it and wrote `x_swingnet` into `swings.json`. The `events` block is still the rule's.

## Did it disturb live detection?

Compared with the earlier run of the same video without SwingNet (`ipad_v5`):

| | Without SwingNet | With SwingNet |
|---|---|---|
| Swings found | 169 | 169, the same ones (impact gap median 0 ms, max 41) |
| Clips lost | 0 | 0 |
| Pose runs | 31,495 | 31,260 |
| Frames pose skipped | 1 of 72,295 | 355 of 72,295 (0.5%) |
| Heat | nominal throughout | nominal throughout |

## What SwingNet cost per clip

All 169 clips got events; no errors.

| Step | Median | Longest |
|---|---|---|
| Decode and crop | 6.6 s | 10.4 s |
| Image layers (Core ML) | 1.3 s | 7.9 s |
| Sequence layers | 0.4 s | 0.6 s |
| Whole clip (median 115 frames) | 8.2 s | 17.9 s |

- SwingNet was busy for 1,399 s of the 2,410 s session (58%), and kept up: nothing was left to do at the end.
- **Decode and crop is 80% of the time.** The crop is a per-pixel loop in Swift, and this was an unoptimised Debug build. A Release build wasn't timed.

## Same answers as the Mac?

The iPad's event times against `tools/swingnet_propose.py --v6` on the Mac, on the same 169 clips (`swingnet_v6.json`): 1,178 of 1,352 events (87%) on the same frame, 1,268 (94%) within one frame. The largest differences are 267 to 399 ms on a few clips. This is agreement between two implementations, not accuracy.

## Not measured

- Accuracy against a person's marks on this run.
- Battery, a Release build, and any Android phone.

SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb).
