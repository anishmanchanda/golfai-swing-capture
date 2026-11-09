# MVP status

**The app works end to end on an Android emulator, and the iOS port has run 6 sessions on an iPad with no clips lost. The 30-minute heat test on a mid-range phone (M6) hasn't been done, and swing accuracy hasn't been measured.**

The main result below was run on an Android 15 emulator on this Mac, or on the laptop. An emulator's battery, temperature and speed numbers say nothing about a phone, so they aren't reported as results.

## The main result

The second brief video (ref 10), 26.5 minutes, played through the app at normal speed, with airplane mode on from 5:00 to 15:00:

| Measure | Result |
|---|---|
| Swings captured | 50 |
| Clips lost, crashes | 0, 0 |
| Files waiting when the network came back | 20 |
| Files waiting 20 s after the session ended | 0 |
| Clips listed but missing on the server | 0 |
| Unplayable clips on the server | 0 |
| Uploaded vs full video | 58 MB of 529 MB (11%) |
| Agreement with the laptop run | 46 swings in common; impact differs by a median of 3 ms, 63 ms at worst |
| Clip start before address | Median 1000 ms, minimum 320 ms |
| Clip end after finish | 240 ms |

**This isn't accuracy.** It shows that the phone pipeline matches the laptop pipeline, and it says nothing about what either misses. Only human labels can measure that.

## Real-phone results (6 Nov)

The same 4 minutes of ref 10, played at normal speed through each phone. Cross-device agreement, not accuracy.

| Measure | Samsung A51 (Android 13, Exynos 9611) | iPhone 15 |
|---|---|---|
| Pose model | MediaPipe Lite, on the CPU | Apple Vision |
| Pose per frame | 253 ms (90 conversion, 163 model) | 22 ms |
| Pose fps over the session | 3.9 | 9.7 (low when idle by design) |
| Swings found, of the 6 the laptop found | 3 | 6, plus 2 more (89.9 s, 106.3 s; both real swings by eye) |
| Clips | 3 | 8, all saved |
| Lost clips, crashes | 0, 0 | 0, 0 |

- **A51 camera:** three streams work, video about 30 fps, clip upright with the charging port on the right. A hand-held wave test and the 30-minute heat test are still to do.
- **A51 temperature bug:** `telemetry.csv` read 29.1°C throughout while the system read up to 30.1°C. It reads a cached value. Fix before the heat test.
- **iPhone:** the Swift swing rule matches Kotlin exactly on cached pose (ref 9: 11 swings, ref 10: 49). Vision needs the hitting area, or it follows the caddie (8 swings without it, 45 with it, 40 shared with MediaPipe).
- **iPhone camera:** a short hand-wave test ran at 30 fps with 3 of 527 frames dropped, and the test clip played upright.
- **iPhone not done:** upload queue and drag-to-mark hitting area aren't built. iOS reports no temperature, only four thermal states, and battery in about 5% steps.
- **The iPhone 15 isn't mid-range, so M6 remains open.** Free signing also means judges can't install this build.

## iPad run (6 Nov)

iPad Air 4, plugged in, each video played at normal speed through the app. The iPad doesn't count for M6 or as the "real phone" in P2, so this is practice. Files are in `results/ipad/`. Clip counts aren't accuracy: nobody has checked them yet.

| Video | Minutes | Clips | Lost | Frames dropped | Pose fps | Pose ms | Heat |
|---|---|---|---|---|---|---|---|
| pro27 | 27.5 | 53 | 0 | 150 | 9.8 | 18 | nominal |
| lefty16 | 16.7 | 30 | 0 | 86 | 8.6 | 19 | nominal |
| hcp15 | 25.9 | 57 | 0 | 1 | 9.0 | 19 | nominal |
| korda24 | 24.0 | 52 | 0 | 0 | 8.4 | 20 | nominal |
| rory40 | 40.3 | 63 | 0 | 464 | 11.7 | 20 | nominal |
| raw44 | 44.5 | 132 | 0 | 358 | 10.0 | 20 | nominal |

- **Crash, fixed:** the first attempt crashed 10:40 into pro27 when a write to `landmarks.csv` failed. A failed log write no longer ends a session. Why it failed is unknown.
- **beginner, not finished:** this 60 fps, 1.78 GB video stopped saving at 16 minutes and lost 14 clips, most likely because only 36 MB was really free. Inferred, not proven. The runner now checks real free space first.
- **Switching apps freezes a file test.** Using Netflix during the first attempt at raw44 and beginner stalled both, so they were rerun.
- **raw44 looks suspicious:** about twice the clip rate of the others, and clips 119, 77, 82 and 64 show almost no movement. Probably false clips, by the numbers only.
- **Review in progress:** the owner is checking clips and leftovers by eye. That isn't the blind labelling the test plan asks for, and it can't measure timing error.

## Must-dos

| ID | Requirement | State | Evidence or gap |
|---|---|---|---|
| M1 | Records a session continuously | **Partial** | Camera mode ran for about 40 s on the emulator's virtual camera. A 30-minute run hasn't been done. Landscape only. |
| M2 | Detects on the phone, saves clips, drops gaps | **Works on emulator** | The run above. Only clips reach the server. |
| M3 | Never misses the start of a swing | **Works on emulator** | Every clip started at least 320 ms before address (the detector's address, not a labelled one). A clip whose start has left the buffer is refused and counted as lost. |
| M4 | 8 events, camera view, handedness | **Partial** | 6 of 8 events. `toe_up` and `mid_follow_through` need the club shaft, which body pose can't see, so they're left out. View and handedness are mostly right but wrong from behind the golfer. |
| M5 | Uploads only clips, survives no network | **Works on emulator** | The run above, against a local mock server. App-kill recovery is unit-tested only. |
| M6 | 30 minutes on a mid-range phone without overheating | **Not tested** | Needs a phone. |

## Other deliverables

| ID | Requirement | State |
|---|---|---|
| P1 | 5+ sessions | 6 run on the iPad, from 7 downloaded. Refs 9 and 10 are edited broadcasts, used for development. |
| P2 | Fed into a real phone at normal speed | 4 minutes on the A51 and iPhone 15; 6 sessions on the iPad, which isn't a phone. Full iPhone run and Android run still to do. |
| P3 | Hand labels | **Not started.** Needs a person. Format and rules are in the test plan. |
| P4 | Full measurements | Blocked by P3 and a phone. |
| P5 | GolfDB event timing | **Not started.** |
| R1 | Installable app | A debug APK builds (28 MB). |
| R2 | Viewer | [tools/viewer.html](../tools/viewer.html). Table, timeline, badge and frame-step were tested. **Video playback isn't confirmed**, because the test browser refused video files. Check it in Chrome. |

## Bonuses

| ID | Bonus | State |
|---|---|---|
| B1 | Instant replay | Not started |
| B2 | Shot or practice | Not started (needs sound) |
| B3 | Tempo | In the result file |
| B4 | Android and iPhone | Android only. The logic is plain Kotlin, ready to share. |

## What real footage found

Synthetic tests passed while all of these were broken. Real video and the emulator caught them.

| Problem | Found by | Fix |
|---|---|---|
| Pose saw the caddie, not the distant golfer | Pose overlays on ref 9 | Hitting-area crop: pose went from 7% to 90% of frames |
| Requiring visible wrists threw away about 80% of good frames | Comparing joint visibility | Wrists aren't filtered |
| Detection collapsed below 15 pose fps (7/36 swings at 10 fps) | Replaying pose at lower rates | Impact can now be found when one frame jumps past it |
| More frames found *fewer* swings (40 at 25 fps, 47 at 15 fps) | Inspecting "extra" detections | 200 ms speed window: 49 at 25 fps, 46 at 10 fps |
| Frame conversion took 79 ms | Timing each stage | Bulk copy: about 11–40 ms on the emulator (varies with load) |
| Encoder shared a thread with pose, stalling video | Reading clip frame counts | Encoder has its own thread |
| App crashed on Stop | Camera test | Shutdown runs on the camera thread |
| Start button hidden under the title bar | Screenshot | Layout respects system bars |
| Failed clip could end the whole session | VP9 test | Failure is recorded, and the session continues |

Detection at lower rates, ref 10, before the speed-window change (compared with the full-rate result at that point):

| Pose fps | Full-rate swings found |
|---|---|
| 15 | 39/40 |
| 10 | 39/40 |
| 8 | 40/40 |
| 5 | 36/40 |

Impact timing gets worse as the rate falls: median 13 ms at 15 fps, 50 ms at 8 fps, 69 ms at 5 fps. **Aim for at least 10–15 pose fps on the phone.**

## Swing rule v2

The rule was redesigned after the owner reviewed the first iPad run. On the five reviewed videos, it found 45 of 53 flagged misses, left 3 of 17 flagged false clips, and lost 17 of 231 clips the review didn't mark as false or unsure. See [DETECTOR_V2.md](DETECTOR_V2.md). The items below that mention tuning or false clips came before this.

## Known problems

- **Thresholds are tuned on the same two videos they're reported on.** Choose new sessions for the held-out test.
- **Recall is unknown.** By eye, the first 12 detections on ref 10 and all 6 of the first run on ref 9 were real swings, but nobody has counted the swings it missed.
- **False clips exist.** One example at 15 fps was at 1246 s. Broadcast camera cuts also caused false clips on the laptop (937.7 s), which can't happen on a stand.
- **Finish times are weak.** Some finish frames show the hands low, and the time often comes from the 1.5 s hold limit.
- **View and handedness are wrong from behind the golfer:** one such swing said `face_on, left`, and Rory is right-handed.
- **Clips start up to one keyframe interval early** (1 s on the camera; median 1000 ms in the test above, whose video has 1.2 s between keyframes). The brief's example pads about 270 ms. A shorter interval is untested.
- **Confidence is a rough score,** not a probability. It's often near 1.
- **Clips have no audio,** so impact uses pose only, and shot vs practice isn't possible yet.
- **Landscape only.** Rotation logic exists and is tested, but only landscape is supported. On the emulator the camera clip came out sideways. That's likely the virtual camera (it rendered as if the device were still portrait, with sensor 90 and display 90), and **it must be checked on a phone**.
- **VP9 test videos can't be clipped.** Convert to H.264 first (see the README). Phone recordings are always H.264.
- **Not built:** heat-based slowdown (D14), and a persistent upload queue across sessions is only tested in unit tests. HTTP is plain for the mock server; a real server must use HTTPS.
- **GolfDB and SwingNet aren't used yet.** GolfDB's CC BY-NC licence needs disclosing if they are.

## Open work (updated 11 Nov)

**Overnight 10–11 Nov:** fine-tune results, the AI review and what needs the owner are in [OVERNIGHT_PROGRESS.md](OVERNIGHT_PROGRESS.md) (summary at the top). Raw outputs are in `results/swingnet_ft/`.

**This section is current. Older sections above may be out of date:** P3 has started, SwingNet is now used for review proposals on the Mac, and the iPad's latest run is `results/ipad_v4/`. Dates: curveball about 11 Nov, deadline 21 Nov. Submission write-up is on hold; the product comes first.

### In progress

| Item | Who | State | Done when |
|---|---|---|---|
| Event review | Owner + Claude | Done. Owner: 107 accepted, 25 no swing, 25 unsure (`*.reviewed.json`). Claude: 357 clips (`*.ai_reviewed.json`; not for scoring or event training) | — |
| Overnight Android run | Keshav | Prompt given, not started as far as we know. Branch `swing-rule-v5`, guide [ANDROID_TESTS.md](ANDROID_TESTS.md) | `results/<label>` branch pushed; compared with `results/ipad_v4` |
| Unplugged 30-minute heat test (M6) | Keshav | Not started. Includes checking one camera clip is upright and starts before the swing (M3) | Numbers in `results/<label>/NOTES.md` |

### Decisions to keep

- **Yesterday's hand marks (`labels/review/events/test_swings.labels.json`) are not to be used.** The owner was working from a wrong event illustration. Don't train on them or report them. The owner may redo them later; if so, they become the blind test.
- **Event definitions:** the corrected illustration, which matches GolfDB. Toe-up and mid-follow-through: club shaft level with the ground. Mid-backswing and mid-downswing: lead arm level with the ground.
- **A swing needs address, top and impact.** The other 5 events can be "didn't happen".
- **Reviews are labels for fine-tuning.** They only improve the product if training happens and wins the test below.
- **GolfPose's detector is not usable without fine-tuning:** club found in 34% of real and 25% of false-clip frames.
- **Branch name:** `swing-rule-v5` holds the v4 rule. Merging to `main` waits on the Android results.

### Next, in order

1. **Blind labels, about 20 swings marked without proposals.** The fine-tuned model doubles accuracy on corrected events (41/82 against 19/82, leave-one-video-out), but scores lower on SwingNet-anchored labels. Only blind labels can settle which is better.
2. **Reject filter.** The fine-tuned clip score below 0.05 rejects 19–20/25 non-swings with 0/107 swings lost in every run; SwingNet rejects 13/25. To ship it, the model has to run on the phone (item 3).
3. **Get event times onto the phone (M4).** The app still gives 6 of 8 events, and SwingNet runs only on the Mac. Needs conversion to Core ML and LiteRT. Check the licence first: SwingNet is CC BY-NC.
4. **Review iPad v4 clip changes.** Build `new`, `dropped` and `ref09` review videos.
5. **Fresh videos for a clean test.** The current 7 have been used for tuning.
6. **Remaining swing-rule problems,** from iPad v4: 18 of 25 known misses and 13 of 17 false clips remain, 4 other clips lost, 8 new clips unverified. Don't tune `Settings.kt` to improve a number.
7. **GolfDB report (P5).** Needs the owner's OK to download clips from YouTube.
8. **Smaller checks:** viewer playback and whether it draws the events (R2), and how much motion blur matters (unmeasured; see whether toe-up and follow-through are corrected most).

### Waiting on others

- GolfAI's reply to the email about what counts as a swing, and the WhatsApp to Mohit Gupta.
- Owner's answers: why rory40 swings 23 and 31 were unclear, and whether hcp15 swing 14 was a short swing. These matter only if the hand marks are redone.
