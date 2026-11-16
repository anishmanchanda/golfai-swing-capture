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

## The v6 SwingNet pipeline on the same clips (15 Nov)

The multistep pipeline from branch `events-v6`: the rule cuts the clip, SwingNet scores every video frame of it, and each event takes its most likely frame. **It runs on the Mac and Colab only, not on the phone.** [`tools/golfdb_v6.py`](../../tools/golfdb_v6.py); per-clip results in `scores_v6.json`. **Measured**, scored once, nothing refitted on GolfDB.

- **v6** is SwingNet plus our fine-tuned sequence layers for address, toe-up and mid-backswing, events forced into order, and a timing prior on address and finish (`tools/swingnet_propose.py --v6`, unchanged).
- The fine-tune and the priors were trained on our 7 range videos and the owner's marks only. Neither saw a GolfDB test clip. SwingNet's own weights were trained on GolfDB's split 1 training videos.
- **The clip is the rule's**, cropped around the golfer from pose, as the phone would cut it. The clip keeps every video frame even when pose ran at 8 fps. A clip the rule didn't find scores 0 of 8.
- **Alignment check:** plain SwingNet on GolfDB's own window and crop gives 72.4%, the same as the first run.

Real-time clips (191), PCE and each event's hit rate in %. The offsets rows are after the impact fix.

| Clip from | Events from | PCE | address | toe-up | mid-backswing | top | mid-downswing | impact | mid-follow-through | finish |
|---|---|---|---|---|---|---|---|---|---|---|
| Rule, 8 fps pose | **Shipped offsets** | **48.6%** | 25 | 30 | 51 | 63 | 61 | 65 | 62 | 31 |
| Rule, every frame | Shipped offsets | 54.5% | 19 | 21 | 56 | 63 | 85 | 86 | 81 | 25 |
| Rule, 8 fps pose | SwingNet | 70.4% | 21 | 83 | 86 | 76 | 96 | 96 | 94 | 12 |
| Rule, 8 fps pose | **v6** | **73.6%** | 35 | 83 | 84 | 76 | 96 | 96 | 94 | 25 |
| Rule, every frame | SwingNet | 70.4% | 23 | 81 | 81 | 80 | 95 | 95 | 92 | 15 |
| Rule, every frame | v6 | 73.2% | 32 | 80 | 83 | 80 | 96 | 95 | 93 | 25 |
| GolfDB's window | SwingNet | 72.4% | 20 | 87 | 86 | 76 | 98 | 97 | 95 | 18 |
| GolfDB's window | v6 | 75.0% | 35 | 86 | 86 | 77 | 98 | 98 | 96 | 24 |

- **On the phone's own clips at 8 fps pose, v6 scores 73.6% against 48.6% for the shipped offsets.** Impact goes from 65% to 96% and toe-up from 30% to 83%.
- **The phone's low pose rate stops mattering for event times.** v6 scores 73.6% on 8 fps clips and 73.2% on full-rate clips, because SwingNet reads the video frames, not the pose.
- **v6 beats plain SwingNet by about 3 points**, all of it on address (21 → 35%) and finish (12 → 25%). Its median address error is 0 ms against SwingNet's +67 ms.
- **The owner's marking style carried over.** The fine-tune was trained on the owner's marks, yet toe-up, mid-backswing and impact didn't lose accuracy on GolfDB's labels.
- **Finish doesn't improve on the offsets** (25% against 31% at 8 fps). v6's finish is a median 100 ms earlier than GolfDB's label.
- **Slow motion: v6 is worse than plain SwingNet** (rule's 8 fps clips: 48.3% against 53.6%; GolfDB's window: 58.6% against 65.8%). The timing priors are in real milliseconds, so they put address and finish in the wrong place (0–1%). A phone at the range doesn't record slow motion.

**A second scoring of the test clips (15 Nov), disclosed so the "scored once" claim stays honest.** I refitted v6's address and finish timing priors on GolfDB's training labels (567 real-time and 483 slow-motion clips with split ≠ 1, labels only, no test labels used) and rescored the saved test probabilities. This is a disclosed experiment. Its numbers aren't adopted, and no other variant will be picked on these clips.
- **Real-time: no gain.** On the rule's 8 fps clips, 73.6% → 73.2%; address 35 → 30%, finish 25 → 27%. GolfDB's typical gaps are address 433 ms before toe-up and finish 600 ms after mid-follow-through, against the owner's 490 and 480 ms.
- **Slow motion: 48.3% → 52.6%** with slow-motion-specific priors (address 1633 ms, finish 2133 ms). This needs GolfDB's slow-motion flag, which a phone never has.

**Not measured:** how long SwingNet takes on a phone, and its heat. It hasn't been converted to LiteRT or Core ML. **Licence:** SwingNet's weights, and so v6, are CC BY-NC 4.0.

## Address and finish within ±100 ms (16 Nov)

GolfAI's reply of 16 Nov on scoring: report GolfDB's standard result at its original tolerance, including address and finish (the tables above). As an additional measure, not a replacement, they also consider address and finish within ±100 ms (about 3 frames at 30 fps) and the absolute timing error in ms.

**Measured**, real-time clips (191), computed from the per-clip errors already saved in `scores.json` and `scores_v6.json`. Nothing was rerun, refitted or chosen for this table. A clip the rule didn't find counts as a miss in the hit rates and is left out of the error columns.

| Clip from | Events from | Swing found | Address within ±100 ms | Finish within ±100 ms | Address, median \|error\| | Finish, median \|error\| | Address, mean \|error\| | Finish, mean \|error\| | Middle six within ±100 ms | Impact, median \|error\| |
|---|---|---|---|---|---|---|---|---|---|---|
| Rule, 8 fps pose | **Shipped offsets** | 188 | 43% | **50%** | 101 ms | 97 ms | 184 ms | 164 ms | 81% | 34 ms |
| Rule, every frame | Shipped offsets | 188 | 31% | 47% | 135 ms | 106 ms | 244 ms | 214 ms | 81% | 18 ms |
| Rule, 8 fps pose | SwingNet | 188 | 33% | 23% | 133 ms | 200 ms | 301 ms | 295 ms | 94% | 0 ms |
| Rule, 8 fps pose | **v6** | 188 | **49%** | 38% | 100 ms | 117 ms | 149 ms | 184 ms | 95% | 0 ms |
| Rule, every frame | SwingNet | 188 | 33% | 23% | 117 ms | 184 ms | 202 ms | 310 ms | 94% | 0 ms |
| Rule, every frame | v6 | 188 | 48% | 36% | 100 ms | 100 ms | 159 ms | 207 ms | 95% | 0 ms |
| GolfDB's window | SwingNet | 191 | 34% | 29% | 133 ms | 167 ms | 703 ms | 311 ms | 97% | 0 ms |
| GolfDB's window | v6 | 191 | 53% | 45% | 67 ms | 100 ms | 147 ms | 182 ms | 97% | 0 ms |

- **At ±100 ms, address and finish are right about half the time at best**, for every method. The wider tolerance roughly doubles the ±1 frame figures (v6 address 35 → 49%, finish 25 → 38%) but doesn't make these two events reliable.
- **The shipped offsets place finish better than SwingNet or v6** on the phone's clips (50% against 23% and 38%), with the smallest mean error (164 ms). On address v6 leads (49% against 43%).
- **v6 beats plain SwingNet on both** (address 33 → 49%, finish 23 → 38% on the rule's 8 fps clips) and roughly halves the mean address error (301 → 149 ms).
- **The middle six events are settled at this tolerance**: 94 to 97% for SwingNet and v6, 81% for the offsets.
- **Slow motion:** v6 gets 0% on address and finish within ±100 ms and SwingNet 2 to 8%, with median errors of 0.5 to 1.6 s. The priors are in real milliseconds; a phone at the range doesn't record slow motion.

## Retrained sequence layers on part of GolfDB's training clips (16 Nov): no real-time gain

**A third scoring of the test clips, disclosed.** The rule for choosing and the two results to report were fixed in [`tools/golfdb_head_train.py`](../../tools/golfdb_head_train.py) and committed (bec9703) before any test score existed. Nothing below was chosen on test clips. **Measured**; full output in [`head_out_partial.json`](head_out_partial.json).

**What it is:** a small new network on top of SwingNet's per-frame image features (BiGRU, about 0.2 M weights), trained to pick one frame per event, with three input variants: features only, plus frame-to-frame motion, plus SwingNet's and v6's event probabilities.

**Trained on a small part of the training split.** YouTube blocked downloads repeatedly, so only 204 of GolfDB's 580 videos were extracted: all 144 test videos and 60 training videos. That is 118 training clips and 24 validation clips (13 real-time), against the planned roughly 900 and 160. The validation fold picked `feat+motion+probs` at epoch 30 on address and finish hit rate, from only 13 real-time clips, so the choice is noisy.

**Baselines reproduce** (re-downloaded videos, same code): SwingNet on GolfDB's window 72.7% (72.4% before), v6 on the rule's 8 fps clips 73.6% (same).

Real-time clips (191), PCE and each event's hit rate in %:

| Clip from | Events from | PCE | address | toe-up | mid-backswing | top | mid-downswing | impact | mid-follow-through | finish |
|---|---|---|---|---|---|---|---|---|---|---|
| Rule, 8 fps pose | v6 | 73.6% | 32 | 84 | 83 | 76 | 96 | 96 | 94 | 27 |
| Rule, 8 fps pose | **v6 + new address and finish** (primary) | **73.2%** | 29 | 84 | 83 | 76 | 96 | 96 | 94 | 26 |
| Rule, 8 fps pose | New network, all 8 events (second) | 74.0% | 29 | 84 | 84 | 86 | 97 | 97 | 89 | 26 |
| GolfDB's window | v6 | 74.6% | 32 | 86 | 86 | 77 | 98 | 98 | 96 | 23 |
| GolfDB's window | v6 + new address and finish | 74.3% | 29 | 86 | 86 | 77 | 98 | 98 | 96 | 24 |
| GolfDB's window | New network, all 8 events | 75.7% | 29 | 88 | 91 | 85 | 96 | 99 | 93 | 24 |

- **Primary result: no gain.** On the phone's own clips, v6 with the new address and finish scores 73.2% against v6's 73.6%. Address drops from 32 to 29%, finish from 27 to 26%.
- **The new network for all 8 events is slightly ahead** (74.0% against 73.6% on the rule's clips, 75.7% against 74.6% on GolfDB's window). The gain is on top (76 → 86%); mid-follow-through gets worse (94 → 89%). About one point, from a model chosen on 13 clips, so I don't read it as a real improvement.
- **Address and finish did not improve with GolfDB's labels either.** That fits everything else tried: they are held poses, and no method here gets them right much more than a quarter to a third of the time at ±1 frame.
- **Slow motion improves a lot** (rule's 8 fps clips: 48.6% → 58.5%; GolfDB's window: SwingNet 65.7% → 72.7%), because the training clips include slow-motion swings and v6's priors are in real milliseconds. A phone at the range doesn't record slow motion, so this doesn't change anything for the app.
- **Not adopted.** A run on the full training split may still be done if the remaining videos can be downloaded; it would be a fourth, disclosed scoring.

## Retrained sequence layers on 91% of GolfDB's training clips (17 Nov): a gain

**A fourth scoring of the test clips, disclosed.** Same script, same rule for choosing and the same two results as the run above, all fixed in [`tools/golfdb_head_train.py`](../../tools/golfdb_head_train.py) before any test score existed (commit bec9703, unchanged since). Nothing was chosen on test clips. **Measured**, one training run, one random seed; full output in [`head_out_full.json`](head_out_full.json).

**What changed from the run above:** only the amount of training data. 539 of GolfDB's 580 videos were extracted (41 training videos were still blocked by YouTube, and one downloaded empty), giving 812 training clips and 147 validation clips (82 real-time), against 118 and 24 before. The validation fold again picked `feat+motion+probs`, at epoch 6.

**Baselines reproduce:** SwingNet on GolfDB's window 72.7%, v6 on the rule's 8 fps clips 73.6%.

Real-time clips (191), PCE and each event's hit rate in %:

| Clip from | Events from | PCE | address | toe-up | mid-backswing | top | mid-downswing | impact | mid-follow-through | finish |
|---|---|---|---|---|---|---|---|---|---|---|
| Rule, 8 fps pose | Shipped offsets | 48.6% | 25 | 30 | 51 | 63 | 61 | 65 | 62 | 31 |
| Rule, 8 fps pose | v6 | 73.6% | 32 | 84 | 83 | 76 | 96 | 96 | 94 | 27 |
| Rule, 8 fps pose | **v6 + new address and finish** (primary) | **74.9%** | 37 | 84 | 83 | 76 | 96 | 96 | 94 | 32 |
| Rule, 8 fps pose | **New network, all 8 events** (second) | **77.4%** | 37 | 84 | 87 | 90 | 97 | 96 | 96 | 32 |
| Rule, every frame | v6 | 73.4% | 31 | 82 | 84 | 78 | 96 | 96 | 93 | 27 |
| Rule, every frame | New network, all 8 events | 76.1% | 36 | 83 | 85 | 90 | 95 | 95 | 94 | 30 |
| GolfDB's window | SwingNet | 72.7% | 21 | 88 | 87 | 76 | 98 | 97 | 95 | 18 |
| GolfDB's window | v6 | 74.6% | 32 | 86 | 86 | 77 | 98 | 98 | 96 | 23 |
| GolfDB's window | v6 + new address and finish | 76.8% | 40 | 86 | 86 | 77 | 98 | 98 | 96 | 32 |
| GolfDB's window | New network, all 8 events | 78.8% | 40 | 87 | 90 | 89 | 97 | 98 | 97 | 32 |

- **Primary result: +1.3 points** on the phone's own clips (73.6 → 74.9%). Address goes from 32 to 37% and finish from 27 to 32%.
- **The new network for all 8 events scores 77.4%**, 3.8 points over v6: 1,183 hits of 1,528 against 1,125. Most of the extra gain is on top (76 → 90%). No event is worse than v6.
- **With GolfDB's own window and crop it reaches 78.8%**, against SwingNet's 72.7% on the same input.
- **Slow motion improves most**: rule's 8 fps clips 48.6 → 59.9%, GolfDB's window 58.6 → 75.9% (SwingNet 65.7%). The training clips include slow-motion swings.
- **Address and finish are still the weak events** at 37% and 32% within one frame. More data helped them by about 5 points each, not more.

**What this is and isn't:**
- It is a measured gain on GolfDB's test split from a model chosen without the test clips.
- It is not on the phone. The app still ships the rule's offsets, and its optional SwingNet path runs v6. Putting this network on the phone needs its weights exported and the Kotlin and Swift sequence code changed from an LSTM to a GRU; that hasn't been done.
- It is one run with one seed, so the size of the gain could move by a point or so on a rerun. That hasn't been measured.
- It is trained on GolfDB, so like SwingNet it is CC BY-NC 4.0: a research baseline, not something to ship commercially.
- The weights are kept locally (`data/golfdb_head/head_chosen_full.pth`, not in git).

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
