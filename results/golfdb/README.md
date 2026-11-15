# GolfDB test split (P5), 15 Nov

The shipped swing rule, scored the GolfDB way on GolfDB's test split. SwingNet, GolfDB's own model, was run on exactly the same clips for comparison. **Measured**, unless a line says otherwise.

## What was run

- **Clips:** all 350 test clips (split 1) from 144 YouTube videos: 191 real-time and 159 slow motion.
  - All 144 videos downloaded as 30 fps copies, so **no clip is missing**.
  - GolfDB's frame numbers are for ~30 fps copies. A 60 fps download doubles every frame number, so the tools only accept ≤31 fps copies.
- **Pose:** [`tools/golfdb_colab.py`](../../tools/golfdb_colab.py) on Colab.
  - It runs MediaPipe Pose Lite (`pose_landmarker_lite.task`, the app's own model file) on GolfDB's bounding box on every frame. The bounding box stands in for the hitting area the user marks.
  - Each clip keeps 3 s before GolfDB's first frame and 2 s after its last.
  - 4.4% of the 150,572 pose rows came out blank (torso not visible).
- **Rule:** [`tools/golfdb_score.py`](../../tools/golfdb_score.py) runs the Swift replay (`ios/.build/release/replay`), with the same rule, settings and event offsets as the apps, at three pose rates:
  - every frame (30 fps), which is what the iPad Air 4 delivered during swings (mean gap 33–35 ms in its `ipad_v4` pose);
  - thinned to 15 fps, a mid-range phone;
  - thinned to 8 fps (about the vivo V2040, which ran 6.2 to 8.4).
- **Scoring** is GolfDB's `util.correct_preds`.
  - An event is right if it is within max(round((impact − address) / 30), 1) frames of the label.
  - For real-time clips that is ±1 frame (±33 ms) in 171 of 191 clips. For slow-motion clips it is mostly ±4 or 5 frames.
  - PCE is the share of the 8 events that are right, averaged over clips.
- **Which swing is scored:** the detected swing that overlaps GolfDB's labelled window most. That choice doesn't use the event labels. A clip with no overlapping detection scores 0 of 8.
- **SwingNet** used the GolfDB repo's `swingnet_1800.pth.tar` with GolfDB's own 160 px preprocessing.
  - It scored **69.4%** over all 350 clips. Its published figures are 71.5% for the repo's weights and 76.1% in the paper, so the frame alignment is right.
  - I also checked crops saved at the labelled address and impact frames of clips 10, 29 and 33 (kept on Colab, not committed), and they show address and impact.
- **Nothing was tuned or refitted** on these clips. The rule, thresholds and event offsets are exactly what ships.

Files:
- `scores.json`: each clip, all three rule modes and SwingNet;
- `swingnet.json`;
- `videos.json`: frame rates and frame counts.

## Results

The tables below are the rule **before** the impact fix in the next section. That fix changes only the 15 and 8 fps rows; `scores.json` holds the results after it.

PCE and each event's hit rate in %. "Swing found" counts the clips where the rule detected a swing overlapping the labelled window.

| Clips | n | Swing found | PCE | address | toe-up | mid-backswing | top | mid-downswing | impact | mid-follow-through | finish |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **Real-time** | | | | | | | | | | | |
| Rule, every frame | 191 | 188 | **54.5%** | 19 | 21 | 56 | 63 | 85 | 86 | 81 | 25 |
| Rule, 15 pose fps | 191 | 187 | **51.6%** | 18 | 21 | 53 | 67 | 73 | 82 | 74 | 24 |
| Rule, 8 pose fps (vivo) | 191 | 188 | **42.0%** | 25 | 30 | 51 | 63 | 46 | 54 | 43 | 24 |
| SwingNet | 191 | 191 | **72.4%** | 20 | 87 | 86 | 76 | 98 | 97 | 95 | 18 |
| **Slow motion** | | | | | | | | | | | |
| Rule, every frame | 159 | 151 | 25.1% | 1 | 46 | 1 | 58 | 69 | 23 | 1 | 1 |
| Rule, 15 pose fps | 159 | 147 | 24.9% | 1 | 47 | 1 | 52 | 40 | 54 | 4 | 1 |
| Rule, 8 pose fps | 159 | 135 | 23.3% | 1 | 44 | 0 | 50 | 28 | 61 | 3 | 0 |
| SwingNet | 159 | 159 | 65.7% | 16 | 79 | 83 | 46 | 96 | 97 | 95 | 13 |

Median timing error on real-time clips, for swings found, in ms (+ means late):

| Pose rate | address | toe-up | mid-backswing | top | mid-downswing | impact | mid-follow-through | finish |
|---|---|---|---|---|---|---|---|---|
| Every frame, \|error\| | 135 | 133 | 40 | 34 | 22 | 18 | 22 | 106 |
| Every frame, signed | +135 | +101 | −7 | −33 | +9 | +3 | +10 | −25 |
| 15 fps, \|error\| | 134 | 100 | 40 | 33 | 30 | 22 | 31 | 99 |
| 15 fps, signed | +134 | +100 | −7 | −33 | +28 | +17 | +28 | −3 |
| 8 fps, \|error\| | 101 | 83 | 50 | 33 | 56 | 47 | 59 | 98 |
| 8 fps, signed | +101 | +67 | −6 | −33 | +55 | +45 | +55 | +48 |

### Camera view (real-time clips, rule at 8 pose fps)

The rule answers face-on, down the line, or nothing ("between face-on and down-the-line") when the shoulder width at address is in between.

| GolfDB label | face-on | down the line | no answer | swing not found |
|---|---|---|---|---|
| face-on (62) | 59 | 1 | 0 | 2 |
| down-the-line (80) | 1 | 57 | 22 | 0 |
| other (49) | 12 | 9 | 27 | 1 |

- **When it answers on face-on or down-the-line clips, it is right 116 times out of 118.** This is the first measurement of view on face-on footage. Before this, only down-the-line test videos had been checked.
- It gives no answer on 22 of 80 down-the-line clips. GolfDB's "other" covers angles in between, so no single answer is right for those.

## Fix: impact at low pose rates (15 Nov)

Before the fix, impact came out later the wider the gap between pose frames. The rule already estimated impact between frames, so the cause was elsewhere. Measured on the owner's 67 marked swings, 8 fps against full rate on the same pose:

| Part of the impact estimate | Shift at 8 fps |
|---|---|
| Total | +35 ms |
| Straight-line interpolation of the band crossing | +20 ms |
| Peak speed averaged over 125 ms, so the extrapolation runs long | +10 ms |
| Swings switching to the reversal path | the rest |

The interpolation runs late because the hands slow down before impact, so a straight line between samples crosses the band late. A parameter-free quadratic through three samples recovered only 8 ms of the shift.

**The fix:** the reported impact moves earlier by lag × (frame gap − 33 ms).
- lag is 0.33 for a band crossing and 0.57 for a reversal (`Settings.kt`, `SwingCore.swift`).
- **Fitted without labels or GolfDB.** The target was that thinning the 11 `ipad_v4` sessions' pose to 8 fps gives the same impact as full rate, using 530 band and 143 reversal swings.
- **Checked at a second rate.** The same values predict the 15 fps shift: 12 ms predicted, 11 ms measured over 764 swings.
- **Detection is unchanged.** The follow-through timing keeps the uncorrected time. Old and new replays give identical swings, with the same address, top and finish, on all 11 iPad sessions and all 5 vivo runs. Mid-downswing, mid-follow-through and finish are fixed offsets from impact, so they move with it.

**On the real phone (measured).** I compared the vivo's own landmarks (`results/android-curveball`) with the iPad's 30 fps pose on 365 matched swings from 5 videos:
- before: vivo impact a median **+40 ms** later than the iPad, median gap 40 ms;
- after: **+13 ms**, median gap 22 ms.

That's agreement between two devices, not accuracy. It shows the phone's answer now depends less on its frame rate.

**On GolfDB (real-time clips, scored once after the fix):**

| Pose rate | PCE before → after | Impact | Mid-downswing | Mid-follow-through | Median impact error |
|---|---|---|---|---|---|
| Every frame | 54.5% → 54.5% | 86 → 86 | 85 → 85 | 81 → 81 | +3 → +3 ms |
| 15 fps | 51.6% → **55.1%** | 82 → 86 | 73 → 85 | 74 → 83 | +17 → +3 ms |
| 8 fps | 42.0% → **48.6%** | 54 → 65 | 46 → 61 | 43 → 62 | +45 → +10 ms |

- Slow-motion clips got slightly worse (8 fps: 23.3% → 22.9%; impact 61 → 47%). The correction assumes real-time hand speeds, and slow motion is outside what the rule is for.
- At 8 fps, impact still misses ±1 frame in 35% of clips. The remaining error is spread across clips more than it is a bias: median |error| is 34 ms with a +10 ms bias.
- **A disagreement between labellers, not fixed here.** The owner's marks put impact about 33 ms later than GolfDB's (median error −33 ms on owner swings, +3 on GolfDB, at full rate, same `+33` event offset). The offset stays as fitted.

## What it means

- **Impact, the swing's most important moment, is right in 86% of real-time clips** at full pose rate, within ±1 frame, versus SwingNet's 97%. Its median error is 18 ms.
- **The phone's low pose rate costs the most.** Before the fix, at 8 fps, impact fell to 54% and PCE to 42%, with impact, mid-downswing and mid-follow-through a median ~45 to 55 ms late. After the fix: 65% and 48.6%, with impact +10 ms (previous section). Below full rate, more pose frames per second is still the biggest lever.
- **Address, toe-up and finish are weak (19 to 25%)** even with pose on every frame. Address and toe-up come out about 100 to 135 ms late.
  - GolfDB marks address and finish as single frames inside long still periods, and SwingNet also scores only 16 to 20% on them. Address and finish are hard to place by any method, not just ours.
  - Toe-up, though, is our own weakness. SwingNet gets 87%. Our toe-up is the rule's address + 167 ms, so it inherits the late address. The club itself, which defines toe-up, isn't in our pose. All 8 events are fixed offsets from the rule's address, top and impact, fitted on the owner's swings (`shared/.../ResultFile.kt`). These results show how they carry over to other golfers.
- **Slow motion (about 25%) is outside what the rule is for.** Its speed thresholds assume real time, and a phone filming a range records in real time.
- **SwingNet is better on every event except finish.** It is a trained network on the GPU that sees each labelled clip with the club. Our rule sees six joints at a few frames a second on a phone CPU. The comparison shows what a heavier model would gain, not a like-for-like contest.
- **Inferred:** the 8 fps rows are thinned from 30 fps pose, not run on the phone. The vivo's own uneven gaps leave its impact +13 ms from the iPad's after the fix, against +10 ms on thinned GolfDB pose, so the thinned rows look close to the phone's behaviour.

## Licence

GolfDB (McNally et al., 2019) is published under **CC BY-NC 4.0**, which permits non-commercial use only. Using it here to evaluate the rule is fine. Training a commercial model on it would not be. No GolfDB videos or frames are committed here, only scores. The videos were downloaded from YouTube to Colab, used and deleted.
