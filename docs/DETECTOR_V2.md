# Swing rule v2

Why the swing rule changed, and how the new one did on the iPad. Every number here is from the owner's by-eye review of the first iPad run. That review wasn't blind and doesn't count as the brief's hand-marking (P3).

## What was wrong (measured)

**Missed swings.** The motion check almost never woke pose. On pro27, brightness change peaked at about 0.004–0.008 on most of the swings measured, and the threshold is 0.012. Pose therefore stayed at 5 fps until the rule thought a swing had begun. Caught swings then ran at about 25 fps. The rule also needed 250 ms of still hands first, and jitter at 5 fps kept using that up.

**Trash clips.** The old rule never checked for a follow-through. On the tuning videos, every clip flagged as trash or unsure rose under about 0.8 torso above address after impact. Good clips mostly rose over 1.1.

## What changed

| Change | Reason |
|---|---|
| No stillness needed before a swing | Jitter at 5 fps was hiding swings |
| Hands must rise again after impact, at least 0.8 torso above address | Separates swings from rehearsals |
| Shoulders must be upright at address | Rejects bending over to tee a ball |
| A rise of 0.15 torso asks for full-rate pose | Wakes pose from the body, not brightness |
| The top may be held, up to 4 s in all | Golfers who pause at the top were missed |
| Clip ends once hands stay down 500 ms | Keeps the finish in the clip |
| Pose lost right after impact still counts if the rise was at least 1.0 torso | Keeps real swings in rory40 |
| Rolling buffer from 9 s to 11 s | The longest allowed swing grew. Peak buffer was 15–16 MB |

The motion threshold is unchanged. It's now close to useless on these videos, and removing it is untested.

## Results on the iPad

Old rule against new rule, all at normal speed. No clips were lost, heat stayed nominal, and pose ran at 10.1–14.2 fps (8.4–11.7 before).

| Video | Clips, old to new | Good clips kept | Good clips lost | Flagged misses found | Flagged false clips left | New clips nobody flagged |
|---|---|---|---|---|---|---|
| lefty16 (tuning) | 30 to 39 | 28 | 2 | 10 of 10 | none flagged | 1 |
| pro27 (tuning) | 53 to 77 | 50 | 1 | 22 of 25 | 0 of 2 | 5 |
| rory40 (tuning, part reviewed) | 63 to 77 | 48 | 1 | 7 of 12 | 0 of 9 | 1, plus 21 in the unreviewed part |
| hcp15 (held back) | 57 to 58 | 44 | 9 | 3 of 3 | 1 of 2 | 10 |
| korda24 (held back) | 52 to 55 | 44 | 4 | 3 of 3 | 2 of 4 | 6 |
| raw44 (not reviewed) | 132 to 145 | unknown | unknown | unknown | unknown | unknown |

Results are in `results/ipad_v3/`. The old run stays in `results/ipad/`.

## How far to trust this

- **Held-back videos aren't fully clean.** Values were frozen in `labels/review/v2_frozen.json` before hcp15 and korda24 were scored. The 500 ms clip-end fix came after, partly from seeing hcp15's and raw44's shorter clips.
- **Flagged misses can be credited wrongly.** Flag times are rough, so a match within 3 s before to 4 s after can pick up a neighbouring swing.
- **New clips aren't verified.** Frame strips suggest most are real swings, but they're only about half a second apart. On hcp15, about 3 of 12 looked false in the run before the fix.
- **Nothing here measures timing error.** Impact times agree with the old rule to a median of 4–10 ms on the five reviewed videos, which only shows the two rules agree.

## Known problems

- **Good swings are lost, mainly on hcp15.** Frame strips suggest about 5 of its 9 lost clips are small drill swings with the hands staying low, and about 2 are full swings. Chips and short drills may be missed everywhere.
- **Two swings in one clip isn't fixed.** The flagged clips (pro27 22, 36, 38 and hcp15 12) each still overlap one clip. If the hands stay down under 500 ms between swings, both land in one clip. An earlier build split more but cut off finishes on raw44: 133 of 145 clips ended within 0.8 s of impact.
- **Still missed:** pro27 0:45, 12:45, 16:10; rory40 0:07, 0:20, 0:37, 2:50, 3:10. Some may be flag-time mismatches: rory40 has a new clip at 2:55.
- **Android and iPhone are untested with this rule.** The code matches on saved pose: Kotlin and Swift gave identical swings on all six videos. The Android app builds, but it hasn't run on a phone. Replay on 5 fps pose is the only evidence for slow phones.

## Second-pass review (owner, by eye, not blind)

Labels are in `labels/review/ipad_v3_review.json`. They replace the "still missed" list above: rory40's 0:07, 0:20, 0:37 and 3:10 are the same swings as 0:03, 0:18, 0:35 and 3:08, and 2:50 wasn't flagged again.

**False clips: 17, plus 3 flagged earlier and still present, out of 451.** All 6 new korda24 clips are false.

| Cause | Clips | Evidence |
|---|---|---|
| Bending, placing a ball, standing up | raw44 70, 91, 130, 142; rory40 35 | Measured: hands start up to 1.8 torsos below the hips and stay below chest height. Seen in frames for raw44 70 and rory40 35 |
| Hands moving at chest height, no swing | korda24 3, 5, 8, 19 | Measured: hands peak at 0.65-0.70 torso. Seen in frames for 3, 5 and 19. Real raw44 swings overlap this range, so this height can't separate them |
| Other handling: basket, bag, pockets, stretching, club flips | hcp15 39, 48, 56; pro27 7; korda24 39, 42 | Seen in frames. Hand height looks like a swing's |
| Not checked in frames here | raw44 94, 139 | Measured only: full-size hand rise |

**Missed: 29 flags, including 1 unsure (rory40 4:38).** Reasons come from a Python copy of the rule that logs why each attempt ended. It matched all 451 iPad clips on impact time.

| Cause | Flags | Count |
|---|---|---|
| A wobble on the way up is taken for the top of the swing | raw44 8:44, 9:22, 18:49, 22:59, 23:43, 27:00, 30:08, 35:29, 43:08, 43:52; rory40 0:18, 0:35; korda24 0:34 | 13 |
| Real rise and fall, but the follow-through stays under 0.8 torso | raw44 12:33, 35:42, 42:29; rory40 0:03, 22:39 | 5 |
| Body out of frame: the video zooms to legs and club, so there's no pose | rory40 6:08, 17:34, 18:04, 28:30, 34:34 | 5 |
| Club held up, attempt times out, and the rule can't restart from there | rory40 3:08; pro27 12:45, 16:10 | 3 |
| Not explained | rory40 10:01 (no attempt logged), rory40 4:38 (unsure); pro27 0:45 (no attempt after the previous clip) | 3 |

The wobble and hold causes are design bugs, not threshold choices. The false clips are the harder problem: hand height alone can't tell handling from a swing.

## Working definition of a swing (owner, 7 Nov; GolfAI hasn't answered yet)

A swing doesn't need all 8 events. It counts if the club goes back from address, changes direction, and comes forward through the ball position. So address, top and impact are required. Toe-up, mid-backswing, mid-downswing, mid-follow-through and finish are marked as "didn't happen" when they don't, and timing error is scored only where both sides have the event.

The current rule doesn't match this: it needs the hands to rise 0.8 torso after impact, which drops light swings.

Replay on saved iPad pose, measured:

- **Lowering that limit to 0.6** finds 13 of the 25 flagged misses in rory40 and raw44 (5 at 0.8), but adds 10 new korda24 clips. By frame strips, 1 is a real swing and 9 are not, so the limit stays at 0.8.
- **Rejecting clips with wrists apart doesn't work as one rule.** Median wrist gap above 0.3 torso rejects 9 of 17 false clips and 128 of 433 others, 124 of them in raw44, where the golfer is small. Outside raw44 it rejects 5 of 11 false clips and 4 of 294 others, but a limit chosen after seeing this can't be called proven.

## iPad run v4: wobble and bending fixes

Normal speed, six reviewed videos plus unreviewed ref09 (31 clips). 0 clips lost, heat nominal throughout, pose 10.1-14.4 fps. Scored against the owner's review of v3, so this is a tuning result, not a clean test. Results are in `results/ipad_v4/`.

| Video | Clips, v3 to v4 | Flagged false clips left | Other clips lost | New clips | Flagged misses found |
|---|---|---|---|---|---|
| lefty16 | 39 to 39 | none flagged | 0 | 0 | none flagged |
| pro27 | 77 to 77 | 1 of 1 | 0 | 0 | none flagged |
| hcp15 | 58 to 58 | 3 of 3 | 0 | 0 | none flagged |
| korda24 | 55 to 57 | 6 of 6 | 0 | 2 | none flagged |
| rory40 | 77 to 76 | 1 of 1 | 2 | 1 | 0 of 12 |
| raw44 | 145 to 151 | 2 of 6 | 2 | 12 | 7 of 13 |
| **Total** | **451 to 458** | **13 of 17** | **4** | **15** | **7 of 25** |

8 of the 15 new clips match no flagged miss and are unverified. Replay on saved pose predicted 5 of 25 found and rory40 3:08 caught; live, 7 were found and 3:08 was not.

## GolfPose club detector test (8 Nov)

GolfPose's small YOLOX-s golfer and club detector, rebuilt in `tools/golfpose_yolox.py`, run on golfer crops at a 0.1 score threshold: 10 frames from each of the 17 flagged false clips and 18 random real clips. Measured, not tuned.

| | Frames with a club | Frames with a golfer |
|---|---|---|
| False clips | 42 of 170 (25%) | 62 of 170 |
| Real clips | 61 of 180 (34%) | 87 of 180 |

It finds golfers near the camera but rarely the club, and misses small far-away golfers. It can't filter false clips as it is. Fine-tuning it on range footage, with ClubheadDB or Roboflow's club-head frames, is the route if the club is needed. About 110–210 ms a frame on this Mac's CPU, so it isn't real-time, but checking only candidate swings could fit.
