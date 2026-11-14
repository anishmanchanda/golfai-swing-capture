# Overnight progress

## Morning summary (11 Nov)
**Result first:**
- **Fine-tuning SwingNet on your 107 swings roughly doubles accuracy on the events you corrected**, measured with each video tested by a model that never saw it.
  - Best variant (step 1, LSTM only, your labels only): 41/82 within ±2 frames, against 19/82 for SwingNet.
  - On all labels it scores lower (700 against 771), mainly on finish.
  - Those labels are SwingNet's own picks, so that test favours SwingNet. Only blind labels can settle which model really places events better.
- **The clearest product gain is the non-swing filter.** The tuned model's clip score below 0.05 rejects 19–20 of your 25 non-swing clips and none of the 107 swings, in every run. SwingNet at the same cut rejects 13. On 333 AI-reviewed swings the models never saw, it rejected 0.
- **I reviewed all 357 pending and unsure clips** (`*.ai_reviewed.json`): 333 swings, 20 unsure, 2 no swing, 2 practice. I fixed 38 finishes that sat on a relaxed pose; raw44's finish problem is real.

**What failed (measured):**
- **Training on my AI labels made every variant worse** (moved 25/82 and 31/82). My event labels are mostly SwingNet's picks, so they pull the model back.
- **Whole-clip pass (5a)** added nothing: 40/82.
- **Retraining the last image blocks (5b)** helped toe-up, the only event that improved on all labels (96 against 91), but hurt address: 38/82 overall.
- **A motion rule for finish** failed: 10/106.
- I stopped 5b-with-AI-labels before it finished, since AI labels had already lost twice.

**Needs you:**
1. **About 20 blind labels:** swings marked without seeing proposals. Without them I can't tell whether the tuned model's address and finish are better or worse than SwingNet's.
2. **Whether to ship the tuned clip score as the reject filter on the phone.** It needs the model on the phone (M4) and the CC BY-NC licence question.
3. **Spot-check a few of my raw44 finish fixes.** 7 were set by rule (mid-follow-through + 22 frames), not by eye.

**Process note:** I wrongly ran training on the 8 GB Mac twice and wasted time on the Colab Drive mount. Everything heavy now runs on Colab via `colab` CLI uploads in 20 MB pieces, with a keep-alive. Raw outputs are in `results/swingnet_ft/`.


## Step 1: first fine-tune (done 10 Nov, measured on Colab T4)
LSTM-only retrain, 1500 steps, learning rate 1e-4, mirror augmentation. Leave-one-video-out over 7 videos, scored on human labels only.

- **Baseline check:** the original SwingNet reproduced its proposals exactly on all 8 events (address 92/92 … finish 106/106).

Within 2 frames of the human label:

| event | all: SwingNet | all: tuned | moved: SwingNet | moved: tuned |
|---|---|---|---|---|
| address | 54/92 | 39/92 | 2/40 | 15/40 |
| toe_up | 93/107 | 92/107 | 9/23 | 13/23 |
| mid_backswing | 105/107 | 105/107 | 5/7 | 7/7 |
| top | 104/107 | 96/107 | 0/3 | 1/3 |
| mid_downswing | 107/107 | 106/107 | 2/2 | 2/2 |
| impact | 101/101 | 100/101 | 0/0 | 0/0 |
| mid_follow_through | 106/107 | 103/107 | 1/2 | 1/2 |
| finish | 101/106 | **53/106** | 0/5 | 1/5 |
| total | 771/834 | 694/834 | 19/82 | 40/82 |

How to read the table:
- **"moved"** counts the events the owner moved by more than 2 frames. It's the fair test, and on it the tuned model is about twice as good: 40/82 against 19/82.
- **"all"** is biased toward SwingNet, because the unmoved labels are its own picks. Even so, the drop in finish, from 101 to 53, is too big to blame on that bias. Top (104 to 96) and address (54 to 39) also fell.
- **Verdict:** the tuned model is better on the events people correct and worse on finish, so it's not ready to replace SwingNet yet.

Clip confidence (mean of the 6 middle events):

| model | accepted median | no-swing median | below 0.1 | below 0.2 |
|---|---|---|---|---|
| SwingNet | 0.64 | 0.04 | rejects 17/25 no-swing, 0/107 swings | rejects 22/25 no-swing, 0/107 swings |
| tuned | 0.72 | 0.01 | rejects 22/25 no-swing, 1/107 swings | rejects 22/25 no-swing, 4/107 swings |

The tuned model separates swings from non-swings more widely, but its cut-off has to be lower. Check which swing it rejects.

## Next
Step 2: find out why finish got worse before adopting the tuned model (see OVERNIGHT_LOOP.md).

## Step 2: finish regression and hybrid (done, measured locally, leave-one-video-out)
- **Finish "regression" is mostly a scoring artefact (inferred from frame strips of 10 clips).**
  - Finish is a pose held for 1–2 s, so ±2 frames is too strict a test.
  - In korda24 #21 and #28, the human label sits after the golfer starts relaxing, and the tuned pick is inside the hold, closer to GolfDB's "frame before the golfer relaxes their final pose".
  - In lefty16, SwingNet often picks a second, relaxed hold with the club vertical, which is after the finish.
- **A motion rule for finish failed:** 10/106 within 2 frames, median 22 frames after the label. Dropped.
- **Hybrid test** (tuned model for address, toe-up and mid-backswing; SwingNet for the rest; split chosen after seeing step 1):

  | | SwingNet | tuned | hybrid |
  |---|---|---|---|
  | all labels ±2 | 771/834 | 700/834 | 757/834 |
  | moved | 19/82 | 41/82 | 38/82 |
  | address, all | 54/92 | 42/92 | 42/92 |

- **Decision:** don't switch proposals.
  - The tuned address fixes 14 of the moved addresses but breaks 26 the owner had accepted.
  - The labels are anchored on SwingNet, so only blind labels can settle this. That needs the owner: about 20 swings marked without proposals.
- **What the tuned model does better (measured):** rejecting non-swings.

  | model | cut-off | no-swing rejected | real swings rejected |
  |---|---|---|---|
  | tuned | below 0.05 | 20/25 | 0/107 |
  | SwingNet | below 0.05 | 13/25 | 0/107 |
  | SwingNet | below 0.1 | 17/25 | 0/107 |

  0.05 was picked from 3 tried cut-offs, so it has to be re-tested on the AI-classified pending clips, which the model never saw.

## Step 3: AI review (in progress)
- **Self-check (measured):** blind on 10 owner-accepted clips, my picks matched the owner on 72/80 events within ±2. That's exactly SwingNet's own agreement, and address was the weakest at 5/10. One clip (lefty16 #19) leaked: I'd seen its label earlier.
- **So:** image review doesn't add frame precision, and AI event labels would only teach SwingNet its own picks. The AI review therefore classifies clips (accepted, practice, no_swing, unsure) and fixes only events in the wrong phase, for example a finish after the golfer has relaxed, or events spanning two swings.
- **Done.** `labels/review/events/<video>.ai_reviewed.json` covers 357 clips:

  | Verdict | Clips |
  |---|---|
  | accepted | 333 |
  | unsure | 20 |
  | no swing | 2 (rory40 #16, #35) |
  | practice | 2 (hcp15 #42, #51) |

  - **Wrong-phase finishes:** I moved 38. 32 are in raw44 (SwingNet picks the relaxed pose near the clip end), the others in lefty16 and pro27.
  - **Inferred finishes:** for 7 raw44 finishes, I set finish = mid-follow-through + 22 frames, the median gap I measured on 13 raw44 finishes fixed by eye, and didn't view each one.
  - **Unsure:** mostly far golfers (ref09), clips starting mid-swing, or two swings in one clip.
- **Cut-off check** on these clips the models never trained on (measured, but with only 4 negatives):

  | model | cut-off | AI-accepted swings rejected | non-swings rejected |
  |---|---|---|---|
  | SwingNet | below 0.1 | 0/333 | 1/4 |
  | tuned | below 0.05 | 0/333 | 2/4 |
  | tuned | below 0.2 | 0/333 | 3/4 |

  - **Measured:** neither model wrongly rejects swings at any of these cut-offs.
  - **Inferred:** the tuned score is a better reject filter. There are too few negatives in pending clips to say more.
- **`tools/swingnet_propose.py --model`** now writes `swingnet_ft.json`, beside `swingnet.json`, for all 7 videos. 24 s per video locally.

## Step 4: retrain with AI labels (next)
- **Done (measured on a Colab T4, leave-one-video-out, scored on human labels only).** Training on the human labels plus 335 AI-labelled clips **made it worse**:

  | | SwingNet | tuned with AI labels | step 1 (human labels only) |
  |---|---|---|---|
  | moved events | 21/82 | 25/82 | 41/82 |
  | moved address | 4/40 | 7/40 | 16/40 |
  | finish, all | 90/106 | 58/106 | — |

  - **Why (inferred):** the AI labels' events are mostly SwingNet's own picks, because I only moved wrong-phase finishes. They pull the model back toward SwingNet's addresses.
  - **Decision:** don't train on AI event labels. They're still useful as swing / non-swing class labels and for the finish fixes.
- **Caveat:** in this run the baseline matched the original proposals only on address 74/92 and finish 83/106, against 100% before. Colab cut its own crops from the clips, and decoding there differs slightly from the Mac. Both columns use the same crops, so the comparison within the run is fair, but its numbers aren't directly comparable with step 1.

## Step 5a: whole-clip LSTM pass (done, measured on Colab, human labels only)
| | SwingNet (whole pass) | tuned (whole pass) |
|---|---|---|
| moved events | 23/82 | 40/82 |
| moved address | 5/40 | 17/40 |
| all labels | 747/834 | 698/834 |
| finish, all | 80/106 | 53/106 |

- **Result:** the same as step 1's chunked training (41/82 against 19/82). The one-pass change adds nothing measurable. Untrained SwingNet does slightly worse with one pass on finish (80 against 90) and top.
- **Reject filter:** the tuned model rejects 20/25 non-swings below 0.05 with no swings lost, again. It's the most consistent gain across all runs.
- **Whole pass with AI labels (measured):** moved 31/82 against SwingNet's 23/82; all labels 710/834.
  - Again, AI event labels make it worse than training on human labels only (40/82).
  - Reject filter below 0.05: 20/25 non-swings rejected, 0 swings lost.

## Step 5b: retrain MobileNetV2 blocks 15–18 too (done, measured on Colab, human labels only)
| | SwingNet | tuned (5b) |
|---|---|---|
| moved events | 21/82 | 38/82 |
| moved address | 4/40 | 10/40 |
| moved toe_up | 8/23 | 15/23 |
| toe_up, all labels | 91/107 | 96/107 |
| all labels | 757/834 | 695/834 |

- **Toe-up** is the only event where any variant beat SwingNet even on SwingNet-anchored labels. That fits the motion-blur idea: retraining the image layers is what helps shaft-parallel events.
- **Reject filter below 0.05:** 19/25 non-swings rejected, 0 swings lost.
- I stopped 5b with AI labels before it finished.

## Second round (10 Nov)
- **Blind marking is set up** (checked in the browser on 3 clips: marks, resume and save work). `data/blind` holds 21 unreviewed swings, 3 per video. Steps are in EVENT_REVIEW_CHECKLIST.md, Part 3. Waiting on the owner.

### Step 7: averaging (done, measured on Colab T4, human labels only). No gain.
Baseline matched the original proposals 100% on all 8 events, so these numbers compare directly with step 1.

| | SwingNet | 3 seeds averaged | hybrid | tuned + SwingNet average | step 1 (1 seed) |
|---|---|---|---|---|---|
| moved events | 19/82 | 40/82 | 37/82 | 34/82 | 41/82 |
| all labels | 771/834 | 704/834 | 761/834 | 725/834 | 700/834 |
| finish, all | 101/106 | 55/106 | 101/106 | 64/106 | 54/106 |
| non-swings rejected below 0.05 (swings lost) | 13/25 (0) | 20/25 (0) | 17/25 (0) | 15/25 (0) | 20/25 (0) |

- **Three seeds** give the same result as one (40 against 41 moved), so step 1's numbers aren't seed luck, and more seeds don't help.
- **Averaging the two models' probabilities** is worse than the hand-picked hybrid on both rows. Dropped.
- Raw output: `results/swingnet_ft/out_cv-seeds.txt`.

### Step 8: held poses scored more loosely (done, measured on Colab; this changes the test, not the model)
Step 1's model again (1 seed; 40/82 moved, 694/834 all on this run). Hits out of 92 addresses and 106 finishes:

| | within 2 frames | within 5 | within 10 |
|---|---|---|---|
| address, SwingNet | 54 | 68 | 83 |
| address, tuned | 39 | 78 | 91 |
| finish, SwingNet | 101 | 101 | 103 |
| finish, tuned | 53 | 61 | 71 |

- **Address:** the tuned model is behind at ±2 frames but ahead at ±5 (78 against 68) and ±10 (91 against 83), even though most of these labels are SwingNet's own picks. Its misses are small ones; SwingNet's are bigger (a quarter are 4 or more frames late).
- **Finish:** the tuned model's misses are real, not a ±2-frame artefact. 35 of 106 picks are more than 10 frames from the label, mostly early (lower quartile 7 frames early). **This corrects step 2**, where I inferred from 10 clips that the drop was mostly a scoring artefact.
- **Still unknown:** whether those early finishes are inside the hold. My "picture barely changed between pick and label" check (image features, cut-off fixed beforehand) fired on almost nothing (0–2 clips), so it can't tell. Only the blind labels can.
- **So:** keep SwingNet's finish. This supports the hybrid (tuned address, toe-up and mid-backswing; SwingNet for the rest), not the tuned model alone.
- Raw output: `results/swingnet_ft/out_cv-held.txt`.

### Step 9: pose plus image (done, measured on Colab T4, human labels only). Small gain, within seed noise.
Both wrists relative to the hips, in torso lengths, plus their speed: 8 numbers per frame from the iPad run's `landmarks.csv`, added as extra LSTM inputs with zero starting weights. All 132 clips have pose.

| | SwingNet | tuned + pose | hybrid + pose | without pose (step 8 run): tuned / hybrid |
|---|---|---|---|---|
| moved | 19/82 | 41/82 | 39/82 | 40/82 / 37/82 |
| all | 771/834 | 703/834 | 761/834 | 694/834 / 754/834 |
| address, moved | 2/40 | 18/40 | 18/40 | 15/40 |
| toe-up, moved | 9/23 | 12/23 | 12/23 | 13/23 |
| non-swings rejected below 0.05 (swings lost) | 13/25 (0) | 22/25 (0) | 18/25 (0) | 20/25 (0) / 15/25 (0) |

- **Not a clear win.** Every row moved by 1–9 events, and step 7 showed seeds alone move "moved" by about 1. It doesn't beat step 1 (41/82 moved, 771/834 all).
- **Address is the one place it may help:** 18/40 moved against 15/40, and within 5 frames 81/92 against 78/92. Finish didn't change (52/106 within 2 frames).
- The hybrid with pose (39/82 moved, 761/834 all, 18/25 non-swings rejected with no swing lost) is the best hybrid so far, by a margin I can't separate from noise.
- **Cost:** the phone would have to feed pose into the event model. Not worth it for this gain.
- Raw output: `results/swingnet_ft/out_cv-pose.txt`.

### Step 11: how long to train (done, measured on Colab T4, human labels only). No gain.
Step 10 (blind labels) waits for the owner's marks. Meanwhile: score the tuned model after 100, 250, 500 and 1000 of its 1500 steps, to see whether address improves before finish breaks. All stopping points are reported; none is picked as the new setting from this test.

| training steps | 0 (SwingNet) | 100 | 250 | 500 | 1000 | 1500 (step 1's setting) |
|---|---|---|---|---|---|---|
| moved | 19/82 | 27/82 | 26/82 | 29/82 | 39/82 | 40/82 |
| all | 771/834 | 745/834 | 720/834 | 706/834 | 717/834 | 694/834 |
| address, moved | 2/40 | 7/40 | 6/40 | 8/40 | 13/40 | 15/40 |
| finish, all | 101/106 | 84/106 | 75/106 | 66/106 | 65/106 | 53/106 |

- **There is no good stopping point.** Finish starts breaking in the first 100 steps (101 to 84), while most of the address gain arrives after step 500. Stopping early gives less of the gain and still loses finish.
- So the finish drop isn't from training too long. The hybrid (tuned for address, toe-up and mid-backswing; SwingNet for the rest) stays the best option: 37–39/82 moved, 754–761/834 all.
- Raw output: `results/swingnet_ft/out_cv-steps.txt`.

### Second round: stopped (10 Nov)
Three ideas in a row failed to beat step 1 (averaging, pose inputs, shorter training), so the loop stopped under its own rule. Step 8 changed only the test. What's left is step 10: the blind marks in `labels/review/blind/blind_marks.json`, which need the owner. The Colab session was stopped.

### Step 10: blind labels (done 13 Nov, measured on Colab T4). The hybrid wins by the rule set beforehand.
The owner marked 21 swings with no proposal shown (`labels/review/blind/blind_marks.json`, 13 Nov).
- **Scored:** the 18 accepted swings (144 events). ref09 #23 was marked no swing and only counts in the clip-score check.
- **Left out:** hcp15 #34 and raw44 #86, both left pending.
  - Owner's note on hcp15 #34: a practice swing that's really two. The golfer stops at mid-downswing and flows back up to toe-up, so the second swing has no address.
  - The other skipped clip was hard to see. The organisers' email puts that kind of footage out of scope.
- **Method:** each video's blind swings are scored by a model trained on the other 6 videos' human labels only (`cv-blind`).
- **Clocks checked first:** every blind clip's start time and fps equal its feature cache's.
- **Decision rule, written before the run:** the hybrid replaces SwingNet only if, over all events, it is closer to the mark at least as often as SwingNet, and its median error in ms isn't worse on address or finish.
- **Sanity check:** SwingNet's picks equal its stored proposals on 144/144 events.

Hits within 2 / 5 frames, and median error. Each video is tested by a model that never saw it:

| event | SwingNet | tuned | hybrid | hybrid closer / tie / SwingNet closer |
|---|---|---|---|---|
| address | 6, 11 of 18 · 147 ms | 9, 13 · 74 ms | 9, 13 · 74 ms | 8 / 5 / 5 |
| toe-up | 16, 18 · 33 ms | 16, 18 · 33 ms | 16, 18 · 33 ms | 2 / 15 / 1 |
| mid-backswing | 18, 18 · 33 ms | 18, 18 · 33 ms | 18, 18 · 33 ms | 4 / 13 / 1 |
| top | 16, 18 · 34 ms | 13, 18 · 40 ms | 16, 18 · 34 ms | 0 / 18 / 0 |
| mid-downswing, impact, mid-follow-through | 54, 54 · 0 ms | 54, 54 · 0–17 ms | 54, 54 · 0 ms | all ties |
| finish | 7, 13 · 126 ms | 6, 12 · 133 ms | 7, 13 · 126 ms | 0 / 18 / 0 |
| **total** | **117, 132 of 144** | **116, 133** | **120, 134** | **14 / 123 / 7** |

- **By the rule written before the run, the hybrid replaces SwingNet:**
  - It's closer to the mark 14 times and SwingNet 7 times.
  - Address median error halves (147 to 74 ms), and finish doesn't get worse (126 ms both).
  - The hybrid's split was itself chosen on 10 Nov after seeing results; this test is the first independent check of it.
- **Small sample:** 18 swings. The address gain is 8 closer against 5, so it's real but not large. Inferred: more blind marks would firm it up.
- **The tuned model alone isn't better** (116 against 117). Its top is worse, which is why the hybrid keeps SwingNet's top.
- **Finish is weak for every model:** only 7 of 18 within 2 frames, median 126 ms. Earlier tests hid this, because their finish labels were mostly SwingNet's own picks. This is now the biggest timing error.
- **SwingNet's address was overrated before:** 6/18 within 2 frames here, against 54/92 on the reviewed labels. That old number came from labels that started as its own picks.
- **The one no-swing clip** (ref09 #23, golfer barely visible) scores 0.33–0.44 on every model, so no reject cut-off would catch it. That footage is out of scope per the organisers' email.
- Raw output: `results/swingnet_ft/out_cv-blind.txt`.

## Third round: address and finish (13 Nov, branch `events-v6`, measured)
Per-frame probabilities from both models came from one Colab run (`dump`). Each clip's probabilities come from a model that never saw its video. Decoding was then tried on the Mac (`tools/decode_events.py`). Every setting is fitted leave-one-video-out, so a swing is never scored by a setting fitted on its own video.

**Two test sets:**
- **Blind:** the owner's 18 blind swings.
- **Moved:** the 40 addresses and 5 finishes the owner moved in normal review, with settings fitted on the other videos' blind swings.

**Caveat:** I tried 6 decoder families and chose the one that held up on both sets, so the blind numbers are slightly optimistic. I had also seen the blind per-clip errors before choosing what to try.

**Winner: a learned timing prior.** Each held pose is picked at the frame with the best (log probability − weight × gap penalty). The gap is the time from the address pick to the toe-up pick, or from the mid-follow-through pick to the finish pick. Its typical value and spread are learned from labels: about 490 ms before toe-up for address, and about 480 ms after mid-follow-through for finish. This is the data-derived version of the owner's "+22 frames" question; it's a soft pull, not a fixed offset.

| | hybrid (current) | prior | other variants |
|---|---|---|---|
| address, blind: within 2 frames, median | 9/18, 74 ms | **11/18, 67 ms** (closer 10, tie 5, worse 3) | plateau 11/18 but no gain on moved; shift mixed |
| address, moved: within 2, median | 14/40, 120 ms | **22/40, 80 ms** (closer 21, tie 11, worse 8) | plateau 12/40; hands-still 16/40 |
| finish, blind: within 2, median | 7/18, 126 ms | 8/18, **90 ms** (closer 4, tie 9, worse 5) | plateau 9/18 · 100 ms; hands-still 7–8/18 · 80–90 ms (9 closer, 8 worse) |
| finish, moved | 0/5, 767 ms | 1/5, 200 ms (closer 3, tie 2) | |

- **Address: a real gain.** Both test sets agree, and on the 40 moved addresses within 2 frames goes from 14 to 22.
- **Finish: median error down a third (126 to 90 ms), but closer and worse are about even (4 against 5).** Within noise; it doesn't make finish worse.
- **By the rule written before scoring, the prior passes:** closer 14 against worse 8 over address and finish, and median ms better on both.
- **Didn't work:**
  - Hand stillness from pose alone (address 1–2/18). Pose is about 20 Hz and noisy.
  - Prior plus hand stillness: no better than the prior alone.
  - Probability-weighted mean frame.
  - A fixed shift.
- **Final settings, fitted on all blind and moved labels:**
  - address: weight 4, gap 490 ms, spread 104 ms
  - finish: weight 8, gap 480 ms, spread 128 ms
- **Still unsolved:**
  - Two blind addresses are at frame 0, so the true address may be before the clip starts. That needs pre-roll, which is not changed here.
  - Finish misses where SwingNet has no signal at the true hold (lefty16 #23, pro27 #26) are only partly fixed.
- Raw output: `results/swingnet_ft/out_decode.txt`.
- **Checks after the first version (measured), which changed what ships:**
  - **The finish prior was effectively a fixed offset.** With the final weight of 8, 412 of 489 clips put finish within 1 frame of mid-follow-through + 480 ms. That's close to the "+22 frames" rule the owner questioned, only with a learned value.
  - **That weight was never validated.** The leave-one-video-out folds chose finish weights between 0.25 and 4 (never 8), and they jump around, so the finish gain is noise. Address was stable: 6 of 7 folds chose 8.
  - **The finish target is open.**
    - REQUIREMENTS.md (GolfDB) defines finish as "just before the golfer relaxes the final pose", the *end* of the hold.
    - My blind instructions said "the first frame of the held end pose", the *start*.
    - In normal review, under the GolfDB wording, the owner kept SwingNet's finish 101/106 times. "SwingNet is late" appeared only with my start-of-hold wording.
    - So the finish prior may pull toward a target that isn't graded. Long holds (pro27 #70) are where the two differ most. **This needs the owner's call.**
- **So v6 ships address only; finish stays SwingNet's.** This split was decided after seeing results. If the owner confirms start-of-hold is the target, the finish prior can come back. It would need a validated weight (about 2) rather than 8.
- **Built in:** `tools/swingnet_propose.py <video> ipad_v4 --v6` writes `swingnet_v6.json` beside `swingnet.json`, which is left unchanged. It's the hybrid (`swingnet_ft.pth` for address, toe-up and mid-backswing) with the address prior: weight 4, 490 ms before toe-up, spread 104 ms. The image layers run once per chunk and feed both LSTMs. A self-test is included. All 7 videos took about 4 minutes on the Mac.
- **Consistency check (in-sample, not a fair test):** on the 18 blind swings, `swingnet_v6.json` gets 127/144 within 2 frames, against 119/144 for `swingnet.json`. Address goes from 6 to 12 of 18 and toe-up from 16 to 18; no event gets worse. This is optimistic: `swingnet_ft.pth` saw all 7 videos' human labels, and the prior was fitted on these marks. The honest estimate is the leave-one-video-out address row: 9 → 11 of 18 on blind, and 14 → 22 of 40 on moved addresses.

## Held-out test, 14 Nov

- The owner blind-marked 60 clips from the 4 new videos: `labels/review/blind_new/blind_marks.json`. 56 marked, 3 unreadable, 1 not a swing.
- Scored by `tools/score_blind_new.py`; summary in `results/swingnet_ft/held_out_summary.md`. Nothing was fitted on these videos.
- **Address (measured):** within 2 frames is 14/56 for SwingNet, 17 for the hybrid and 20 for v6; median error 133, 125 and 67 ms. v6 against the hybrid: closer 34, tie 9, worse 13.
- **Finish (measured):** SwingNet's is 7/56, 167 ms. The finish prior dropped on 13 Nov, with its numbers unchanged, gets 25/56, 50 ms (closer 40, tie 8, worse 8). A fixed +480 ms gets 22/56.
- The owner's end-of-hold finish is a median 500 ms after mid-follow-through, about where the start-of-hold marks were (546 ms). The definition change didn't move the marks.
- adam22 (backlit) is weak on address (1/12) and the two mid events. It's reported separately.
- **Not changed:** v6 still ships address only. Restoring the finish prior is the owner's call.

## Keshav's Android results, checked 14 Nov

- **Landscape-only build, `origin/results/android-v2040-held` (`740b7d4`): verified.** I re-ran `compare_results.py` on his four `result.json` files against `results/ipad_v4`. Swings in common are 0 on all four; phone clips against iPad clips are 6/39, 2/75, 1/157 and 9/69. These match his NOTES.md.
- **Upright build: not verified.** `results/android-upright` wasn't pushed when I checked. His reported 39/39 (johnnydtl29) and 69/75 (johnnyfo29) in common are his numbers, not checked by me.
- Both upright code commits (`61945da`, `03391cd`) are reviewed by reading only: `results/android-upright-review.md`.
- **14 Nov, owner's decision:** the finish prior is back in v6 (`HELD_PRIOR` in `tools/swingnet_propose.py`: weight 8, 480 ms, 128 ms). v6 is now 25/56 on finish on the held-out marks. The `swingnet_v6.json` files already on disk predate this change; rerun `--v6` to refresh them.

## Night of 14 Nov: my own marks (owner does no more review)

**Pilot, 5 clips** (ye40 #1 and #123, johnnydtl29 #3, johnnyfo29 #68, adam22 #32). I marked them by eye from `tools/frame_sheet.py` sheets, without seeing the owner's marks or any proposal, then compared them with `tools/compare_marks.py`.
- **Close agreement (measured, 5 clips):** toe-up 5/5 within 2 frames, impact 5/5, mid-follow-through 4/5, mid-backswing 3/5.
- **Systematic offsets, all with me later:** address +12 frames (1/5), top +6 (2/5), finish +17 (0/5).
- **Cause (seen by comparing the frames):** the owner marks the *start* of each still phase: first settled at address, first frame at the top, first frame of the final pose. I marked the end. SwingNet's top is also late (+66 ms on the 56), so it likely follows the end-of-pause reading too.
- **For the other 51 clips** I use the owner's convention. These 5 are training examples, so they're reported apart from the test.
- **Caveat on my marks:** after 21 clips (5 pilot plus 16 test) I looked at a running agreement tally: toe-up 21/21, impact 21/21, finish 0/21 with me 6 frames early. My rules are now fixed: address about 12–15 frames (0.25 s) before takeaway, top at the first frame of the pause, finish at the first frame of the settled pose. I made no changes after seeing the tally and won't look again until all 56 are marked. Clips 22–56 are still not fully blind to that one look.

### My marks against the owner's, all 56 clips (measured, 14 Nov night)

Clean set: 50 clips, leaving out the 5-clip pilot and johnnyfo29 #28, whose owner marks I'd seen. These are within-2-frames counts against the owner's marks, with v6 alongside on the same clips:

| Event | Me | v6 |
|---|---|---|
| Address | 23/50 | 22/50 |
| Toe-up | 39/50 | 40/50 |
| Mid-backswing | 26/47 | **32/47** |
| Top | **29/50** | 25/50 |
| Mid-downswing | 21/47 | **35/47** |
| Impact | 48/50 | 49/50 |
| Mid-follow-through | 42/50 | 44/50 |
| Finish | 10/50 | **28/50** |

- **I'm no better than v6 on any event except top, and there only by 4 swings.** On the mid events and finish I'm clearly worse.
- **Finish:** I mark the first settled frame, while the owner marks later in the hold. v6's "+480 ms" lands closer to the owner.
- **Mid-downswing:** my marks run about 3 frames late, because the lead arm is hard to see when it passes level on the way down.
- **Conclusion:** step 2, marking more clips myself to grow the test set, isn't justified. My marks would add noise, not a better answer key. Skipped, as the plan set out.
- Saved as `labels/review/blind_new/claude_marks.json`, marked as AI marks. It records the pilot clips, the clip I'd seen, and the interim look after 21 clips.

### Step 3: what v6's big misses are (over 5 frames from the owner), 50 clean clips

Each miss is sorted by my independent mark. If I'm within 3 frames of the owner, the model is wrong. If I'm within 3 frames of v6, the owner's mark is questionable. Otherwise it's unclear. My marks are AI marks, so this is inferred, not measured truth.

| Event | Model wrong | Mark questionable | Unclear |
|---|---|---|---|
| Top | **7** | 0 | 5 |
| Address | **6** | 2 | 5 |
| Toe-up | 3 | 0 | 0 |
| Finish | 1 | 3 | 3 |
| Mid-backswing | 0 | 3 | 1 |
| Mid-downswing | 0 | 2 | 0 |

- **Top: the model is late, not the marks.** Every big top miss has v6 6–12 frames *after* the owner. Where my mark is clear, it sides with the owner: the first frame the club stops going back. SwingNet seems to put top at the end of the pause, when the downswing starts. That's the median +66 ms seen on all 56.
- **Address: v6 is early on adam22.** In 5 of adam22's misses, v6 is 9–20 frames *before* the owner, and my marks agree with the owner. adam22's address-to-toe-up gap is shorter than the others' (median 333 ms, against 384–500 ms for the other three videos). v6's prior pulls toward 490 ms before toe-up, too far back for this golfer. That's a limit of a fixed gap prior.
- **Finish: mostly a matter of definition.** Only 1 of 7 big finish misses is clearly the model. In the rest, the "right" frame inside a long hold isn't well defined: the owner, v6 and I each pick a different point.
- **Mid-backswing and mid-downswing:** no clear model errors. The few big misses lean toward the owner's mark being off.

### Step 5: top and finish, fitted on the old videos, tested once on the held-out marks (measured)

Script: `tools/test_top_finish.py`; output in `results/swingnet_ft/out_top_finish.txt`.

*Counting note:* this script rounds errors to the nearest frame before testing "within 2". `score_blind_new.py` didn't round, and so missed marks that sat 2.01 frames away only because times are stored in whole ms. The counts here are therefore higher (SwingNet top 28 against 24; finish prior 31 against 25). Within each table, the methods compare fairly.

- **Finish weight: confirmed.** Fitted on the old videos alone (23 blind and moved finishes), the best weight is 8, the shipped value. On the 56 held-out finishes:

  | Finish | Within 2 frames | Median error |
  |---|---|---|
  | SwingNet | 11/56 | 167 ms |
  | Prior, weight 8 | **31/56** | 50 ms |

  The prior is closer on 40 swings, tied on 8 and worse on 8. Weight 4 ties it on the test (31/56, 42 ms). Weight 8 was the one chosen without seeing these marks, so it stays.
- **Top: a small gain, not shipped.** The best fixed shift on the old videos is −33 ms. On the held-out tops:

  | Top | Within 2 frames | Closer / tie / worse vs SwingNet |
  |---|---|---|
  | SwingNet | 28/56 | |
  | Shifted −33 ms | 31/56 | 38 / 3 / 15 |
  | Plateau start | 26/56 | 20 / 18 / 18 |

  The plateau start is no better.
  - The old blind tops gave almost nothing to fit on: SwingNet already got 17/18, with a median offset of −1 frame. The new videos are where it runs late.
  - So the −33 ms shift is a weak, one-way result. It's recorded for the owner, not built in.

### Closer look: the three worst top misses, every frame from the owner's mark to v6's (14 Nov, ~03:45)

- **adam22 #62** (owner 73, v6 85, 60 fps): the club is still at the top from about frame 70 to 79 and starts down at 80–81. By 85 the hands are at chest height. **v6 is in the downswing, not at the top.** The owner's mark sits inside the pause.
- **adam22 #65** (owner 56, v6 68): the club is still from about 53 to 61 and starts down at 62. At 68 the hands are near the hips. **v6 is well into the downswing.**
- **johnnyfo29 #37** (owner 25, v6 34, 30 fps): the hands are high and nearly still from 22 to 31, and the club starts down at about 33. **v6 sits at the end of the pause, where the downswing starts.** The owner's mark is at the start of the pause.
- **Reading (seen in the frames, 3 clips):**
  - These golfers pause at the top for 150–300 ms, so "where the club changes direction" covers a span of frames, not one frame.
  - The owner marks the start or middle of the pause. SwingNet marks its end, and in the backlit adam22 clips it lands even later, inside the downswing.
  - The −33 ms shift from step 5 moves the right way but is too small for the adam22 cases (−12 frames at 60 fps is −200 ms).

### Closer look: adam22's early addresses (seen in the frames, 2 clips, ~03:50)

- **adam22 #9** (v6 54, owner 70, 60 fps): frames 51–78 look nearly identical, with only small hand and club adjustments. The takeaway starts around 79–85.
- **adam22 #21** (v6 38, owner 50): frames 35–62 are also nearly identical.
- **Reading:** both v6's frame and the owner's sit inside one long still hold (0.4–0.5 s) with no visible "set" moment. The 200–270 ms gap is a choice of point inside stillness, not a missed motion. This softens the earlier finding "v6's prior is too far back on adam22": the owner marks later in the hold, v6 earlier, and both are defensible. It is unverified whether other adam22 addresses follow the same pattern.

### Missed swings (step 6), done 14 Nov ~05:00

Full write-up: `results/swingnet_ft/missed_swings.md`. Tools: `tools/rule_trace.py` (Python port of the swing rule, validated against the iPad's clips) and `data/sheets/gap_strips.py` (not committed; data/ is ignored).
- **Inferred:** at least 30 full swings with no iPad clip, against 340 clips (johnnyfo29 10, adam22 15, ye40 5, johnnydtl29 0). The iPad found at most about 92% of the swings in these videos.
- **Measured:** 21 of the 29 reached impact and were then rejected because the hands didn't rise 0.80 torso lengths above address afterwards; 7 failed timing rules; 1 unexplained.
- **Measured what-if, nothing applied:** lowering `minFollowRise` to 0.6 adds 4, 2, 1 and 33 clips on johnnyfo29, johnnydtl29, ye40 and adam22. No single threshold fixes it, and adam22 floods.
- **A correction to myself:** my first explanation (comparing hand heights by eye) wrongly suggested the clipped swings differed from the missed ones. The port, which reproduces the iPad's clips exactly, is the evidence; the crude metric is dropped.
- **Checked in frames, 14 Nov ~04:30:** the 43 extra clips a lower `minFollowRise` (0.6) would add. 5 recover a real unclipped swing, 2 are second swings inside an existing clip, 36 are not swings (waggles, bending, walking). So 0.6 recovers 4 of the 29 and adds 36 false clips. Nothing applied.

### The phone rule's own event times against your blind marks (measured, 14 Nov ~04:30)

Full write-up: `results/swingnet_ft/rule_event_times.md`. The product's times come from the pose rule, not SwingNet.
- **On your 56 new marks, within 2 frames:** address 4, top 42, impact 18, finish 0. Top is better than SwingNet's (28); the other three are far worse than v6 (23, 53, 31).
- **Systematic offsets:** address about +300 ms late, finish about +1050 ms late, impact about −80 ms early.
- **Constant corrections fitted on the old 18 blind swings only, tested on the new 56:** address −266 ms (4 → 16), top +34 ms (42 → 46), impact +33 ms (18 → 35), finish = rule's impact + 674 ms (0 → 27, median 56 ms; the old gap's middle half 573–830 ms, the new one's 646–780 ms).
- **Nothing applied.** It would be a change to the phone code's reported times (not the clip bounds), so it's for the owner and Keshav.
- **All 8 events from the rule's anchors (`tools/rule_offsets.py`; anchor and distance fitted on the old 18 only, scored once on the new 56):** toe-up 24/56, mid-backswing 31/53, top 46/56, mid-downswing 40/53, impact 35/56, mid-follow-through 18/56, address 7/56 (from the top; 16/56 from its own time −266 ms), finish 12/56. The earlier finish figure of 27/56 chose the impact anchor after seeing the new results, so it's flattered; the old-videos-only protocol gives 12/56.

### Keshav's upright results, checked 14 Nov ~04:30 (`origin/results/android-upright`, `9dcdacc`)

- **Verified** against `results/ipad_v4` with `compare_results.py`: johnnydtl29 39 in common (2 phone-only, 0 iPad-only), johnnyfo29 69 (3, 6), ye40 155 (3, 2), adam22 41 (25, 28), lefty16 39 of 39 (1 phone-only). All match his NOTES.md. Four portrait videos: 304 of 340 in common, from 0 on the landscape-only build.
- His readings of johnnyfo29 (3 iPad-only swings with a phone clip about 1.7 s earlier) and adam22 (impact pairs 1.2–1.8 s apart) check out in the result files.
- **Cross-check with my missed-swing list:** the phone has a clip, with no iPad clip beside it, for 11 of my 30 unclipped swings (adam22 9/15, ye40 2/5, johnnyfo29 0/10).
- **Phone event times vs your blind marks (51 shared swings, within 2 frames):** address 1, top 41, impact 35, finish 0 (iPad rule: 3, 41, 18, 0). With the corrections fitted on the old iPad videos, not refitted: address 12, impact 42, finish 27, top 35 (the top correction hurts here: 41 → 35).
- Not checked: the upright camera test and the heat test (need the phone and the owner); the second upright commit is reviewed by reading only.
