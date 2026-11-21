# Swing Capture: what we did, day by day (4–17 Nov 2026)

Team Notfound, GolfAI Challenge 1, Lane 1A (Swing Capture). Anish Manchanda (owner) with Claude Code; Keshav Goel ran every Android phone test on his vivo V2040 and Windows PC.

This is the full record: what was built each day, what was measured, what improved, what failed or was lost, and what we decided. Every number comes from a file in this repo, named by path. **Measured** means a run produced it; **inferred** means it was reasoned from the code or the data, not run. Times are IST.

## The short version

| Date | Where we stood at the end of the day |
|---|---|
| 4–5 Nov | Lane 1A chosen. Requirements, design and test plan written before any code |
| 6 Nov | App works end to end: Android, iOS port, shared Kotlin logic. Emulator, Samsung A51, iPhone 15, iPad: no clips lost. Accuracy not measured |
| 7 Nov | First by-eye review showed missed swings and junk clips. Swing rule rewritten (v2, v3). Clarifying email sent to GolfAI |
| 8 Nov | First run on the target phone (vivo V2040): crashed on the first frame, fixed; 6 videos, 427 clips, 0 lost |
| 9–11 Nov | SwingNet fine-tuned on the owner's corrected events: twice as good on the events he moved. Heavy work moved to Colab |
| 12 Nov | GolfAI's scope reply received. Owner's first blind marks |
| 13 Nov | Event timing "v6" (SwingNet + timing prior). 4 new held-out videos. **Android failed on all 4**: they're portrait videos and the app was landscape-only |
| 14 Nov | Upright support: Android went from 0 to 304 of 340 swings matching the iPad. Held-out blind test confirms v6 on address. Curveball pack received |
| 15 Nov | Curveball build on both platforms; vivo 5 videos, 422 clips, 0 lost. Upload outage test passed. **Live camera clips were noise on the vivo.** GolfDB benchmark: shipped app 48.6%, v6 73.6%. SwingNet running on the iPad |
| 16 Nov | GolfAI's scoring and licence reply. Model comparison written. GolfDB retraining hit YouTube blocks and lost Colab sessions; first try gave no gain. Submission layout started; event-order defect found and fixed |
| 17 Nov | Retraining on 812 GolfDB clips: 77.4% (research only). Status, technical note and README rewritten. Review page built. SwingNet measured on the vivo. Clips on Drive. Camera diagnostic running |

**Where it stands (17 Nov evening):**
- **Works:** swing capture on real phones from video files, with all 8 events per swing, and an upload queue that survives the network dropping.
- **Fails:** the live camera on the vivo produces unreadable clips. This is the biggest open problem.
- **Event timing on GolfDB:** 48.6% for the shipped app, 73.6% with the optional on-device SwingNet path.

---

## 4 Nov (Wed): choosing the lane

- Read the three challenge briefs and compared Lanes 1A, 2B and 3.
  - Lane 3 looked easiest, and so probably the most crowded.
  - 2B depended on luck with YouTube data.
  - **1A was chosen** because it rewards a well-built product over a lucky dataset.
- Before writing any code, discussed the design: why detect on the device, how to keep iOS and Android identical, and that a curveball would come later.

## 5 Nov (Thu): plan before code

- Considered building iOS first for the cross-platform bonus. Kept Android as the primary target because the brief requires a **mid-range** phone (M6).
- Wrote the expectations first, as the owner asked: [REQUIREMENTS.md](REQUIREMENTS.md) (IDs M1–M6, P1–P5, R1–R4, B1–B4), [DESIGN.md](DESIGN.md), [archive/PLAN.md](archive/PLAN.md), [TEST_PLAN.md](TEST_PLAN.md).
- Downloaded the brief's reference videos.

## 6 Nov (Fri): first working app on four devices

**Built** (commit `e2dcd5e`):
- The Android app: Camera2, MediaCodec, MediaPipe Pose Lite.
- The shared Kotlin core: swing rule, rolling buffer of encoded frames, pose scheduling, result file, upload queue.
- The iOS port, in Swift with Apple Vision.
- Test tools and docs.

**Measured** (the 6 Nov `docs/MVP_STATUS.md`, in git at `e2dcd5e`):

| Where | Result |
|---|---|
| Android emulator, 26.5-min reference video, network off for 10 min | 50 swings, 0 clips lost, 0 crashes. The queue drained to 0 after the network came back. Uploaded 58 MB of 529 MB (11%) |
| Samsung A51 (2020) | Pose 253 ms a frame, 3.9 fps. Found 3 of the 6 swings the laptop found. Too slow |
| iPhone 15 | Pose 22 ms, 9.7 fps. All 6 swings, plus 2 real ones the laptop missed. The Swift rule matches Kotlin exactly on the same pose |
| iPad Air 4, 6 range videos (2.9 hours) | 387 clips, 0 lost, thermal state nominal |

**Problems and fixes:**
- The iPad crashed 10:40 into one video on a failed log write. A failed log write no longer ends a session.
- A 60 fps video stopped saving clips at 16 minutes and lost 14. The most likely cause is that the iPad had only 36 MB free (inferred). The runner now checks free space first.
- The A51 read a cached temperature.

**Decisions:**
- Test with public YouTube range sessions played through the app at normal speed, not self-recorded footage. We're indoors, not at a range.
- The owner's 8 GB Mac can't run an emulator for long, so Keshav agreed to run the Android tests on his **vivo V2040** (Snapdragon 730G, 8 GB): a real mid-range phone.
- Wrote [ANDROID_TESTS.md](ANDROID_TESTS.md) and a prompt so his Claude Code could run the tests on Windows.

## 7 Nov (Sat): the first review, and a new swing rule

**The owner reviewed the iPad clips by eye** and found two problems (measured, [DETECTOR_V2.md](DETECTOR_V2.md)):
- **Missed swings:** the motion check rarely woke pose, so pose stayed at 5 fps until a swing was already under way.
- **Junk clips:** the rule never checked for a follow-through, so rehearsals, waggles and teeing up a ball became clips.

**Swing rule v2 and v3:**
- No stillness needed before a swing.
- The hands must rise again after impact.
- Shoulders upright at address.
- The body wakes full-rate pose, not a change in brightness.
- A pause at the top is allowed.
- Buffer from 9 s to 11 s.

Result on the iPad, misses the owner had flagged that the new rule now finds: 10 of 10 on lefty16, 22 of 25 on pro27, and 3 of 3 on each of the two held-back videos.

**Also:**
- Emailed GolfAI four sample clips, asking what counts as a swing.
- Built a hand-marking tool, SwingNet event proposals and an accept-or-correct review page. Ran iPad v4.
- Realised the brief uses GolfDB's definitions for the 8 events, and that SwingNet (GolfDB's model) already proposes them. That saved the owner from marking everything by hand.

## 8 Nov (Sun): first run on the target phone

**Keshav's first overnight run** (branch `android-v2040`, `results/android-v2040/NOTES.md`, measured):
- The app **crashed on the first frame** of every video on the vivo: its hardware decoder returned buffers with no CPU-readable data. Fixed by decoding to CPU images (`891894a`).
- After the fix: 6 videos, **427 clips** against the iPad's 458, pose at 6.3–7.6 fps, **0 clips lost**.

**The owner's event review:**
- 15 clips per video.
- Motion blur makes toe-up and mid-follow-through hard to place.
- A club detector (GolfPose) was tried on the flagged clips and didn't help.

## 9–11 Nov: fine-tuning SwingNet

- Training on the 8 GB Mac froze it twice, so **all heavy work moved to Google Colab** (through the `colab` CLI, with uploads in 20 MB pieces).
- **Fine-tune on the owner's 107 reviewed swings** (`docs/archive/OVERNIGHT_PROGRESS.md`, measured, each video tested by a model that never saw it):
  - On the events the owner moved: **19/82 → 41/82** within 2 frames.
  - Finish got worse: 101 → 53 of 106 on all labels.
- A clip-score filter rejected 19–20 of the 25 non-swing clips and none of the 107 swings.
- **What failed:**
  - Training on AI-made labels made every variant worse.
  - A whole-clip pass and retraining the image layers didn't help.
  - A motion rule for finish got 10 of 106.
- Claude Code reviewed the 357 remaining clips and fixed 38 finishes.

## 12 Nov (Thu): GolfAI's scope reply

GolfAI's answer to our four sample clips:
- An aborted swing (backswing without a downswing) is not a complete swing.
- A pause at the top still counts.
- Short pitches and compact shots count.
- Both practice swings and shots should be captured.
- Close-ups showing only the legs and club are out of scope.
- The main scenario is a continuous range session from a fixed phone, face-on or down the line.

The owner marked 21 swings blind (without seeing any proposal) and re-checked 52 clips.

## 13 Nov (Fri): v6, new videos, and an Android failure

- **Blind scoring** (`345739c`): a hybrid beat SwingNet on address. The hybrid uses our fine-tuned layers for the early events and SwingNet for the rest.
- **v6** (`702b157` to `0a0e6d4`): the hybrid plus a learned timing prior for address. On the owner's 18 blind swings, address within 2 frames went from **9/18 to 11/18**, and the median error from 74 to 67 ms (`results/swingnet_ft/third_round_summary.md`).
- **4 held-out videos added** (johnnydtl29, johnnyfo29, ye40, adam22), because the first 7 had become training data. iPad v4 ran them.
- **Android failed on all 4** (branch `android-v2040-held`, `results/android-v2040-held/NOTES.md`, measured): **0 swings in common with the iPad**. On ye40, for example, the phone made 1 clip against the iPad's 157. The cause: the videos are portrait, and the app squeezed them into a landscape frame.
- **The owner stopped manual labelling** from this day on. Review moved to Claude Code.

## 14 Nov (Sat): upright support, held-out test, curveball

- **Upright support** (Keshav and Claude Code, `61945da` and `03391cd`):
  - The app now reads each video's shape and rotation, and turns the pose input upright itself.
  - Result (measured): **0 → 304 of 340 swings in common** with the iPad on the 4 portrait videos. lefty16 was unchanged (39 of 39).
- **Held-out blind test: 60 clips the models never saw** (`results/swingnet_ft/held_out_summary.md`):
  - 1 of the 60 random clips was not a swing.
  - Address within 2 frames: SwingNet 14 of 56, **v6 20 of 56**.
  - Restoring the finish prior took finish from 7 of 56 to 25 of 56.
- **Missed swings studied:** 29 full swings had no clip, and the follow-through rule had rejected 21 of them.
- **Event times from the rule alone:** the 8 events are set as fixed offsets from the rule's address, top and impact. The offsets were fitted on the old videos and tested on the new ones.
- **The curveball arrived:** a `swing_manifest` JSON per video, a mobile interface to review and export clips, and a demo recording.

## 15 Nov (Sun): the busiest day

**Curveball build on both platforms** (`91d4636`, `9a19608`):
- Short-finish swings are kept, and marked as such.
- 750 ms of video is kept before address.
- `swings.json` holds all 8 events, frame numbers, and nulls with a reason.
- The Swift replay gives exactly the same swings as Kotlin on 4 videos.

**Device runs** (measured):
- iPad v5: 4 videos, 381 clips, 0 lost.
- vivo `android-curveball`: 5 videos, 2.3 hours, **422 clips, 0 lost**, peak 36.6 °C, no throttling. The phone matches a replay of its own pose exactly.

**The owner's blind check of short-finish swings:** 31 of the 37 were real (8 shots, 23 practice swings) and 6 were not swings. All 15 ordinary swings checked were shots.

**Keshav's M6 tests** (`results/android-m6/NOTES.md`, measured; we didn't see this branch until 16 Nov):
- **Upload outage test: passed.**
  - Server down for 5 minutes: the queue rose to 13 and drained to 0.
  - All 42 clips arrived byte-identical.
  - 55.8 MB uploaded against a 199.9 MB video (28%).
- **30-minute heat test, live camera, unplugged:**
  - Battery 98% → 78%, 33.9 → 43.0 °C, no throttling, 0 clips lost.
  - **But every camera clip decoded to grey and green noise, and the session found only 1 swing.**

**GolfDB benchmark** (`results/golfdb/README.md`; GolfDB's 191 real-time test clips, scored at GolfDB's tolerance):

| Step | PCE, all 8 events |
|---|---|
| Shipped rule, pose on every frame | 54.5% |
| Shipped rule at 8 pose fps (the vivo's rate) | 42.0% |
| + impact correction for slow pose rates | **48.6%** |
| SwingNet on the rule's clips | 70.4% |
| **v6 on the rule's clips** | **73.6%** |

**SwingNet on the phone:**
- Android: sequence layers in Kotlin, image layers in LiteRT.
- iOS: image layers in Core ML, sequence layers in Swift.
- Both match PyTorch.
- On the iPad: 8.2 s a clip, the same 169 swings, 0 lost.

**Tried and dropped:**
- Priors refitted on GolfDB's training labels: 73.6% → 73.2%.
- Address and finish from video stillness: no gain.

**Emailed GolfAI** about how address and finish are scored, and whether a CC BY-NC model is allowed.

## 16 Nov (Mon): GolfAI's scoring reply, retraining battles, cleanup

**GolfAI replied:**
- Follow GolfDB's definitions.
- Report GolfDB's standard score, plus address and finish within ±100 ms and the error in ms.
- SwingNet is fine as a disclosed research baseline.
- Include a comparison of the alternatives.

Done the same day: the ±100 ms table and [MODEL_COMPARISON.md](MODEL_COMPARISON.md).

**GolfDB retraining** (new sequence layers trained on GolfDB's own training clips):
- YouTube blocked downloads on Colab, and later on the Mac.
- Colab sessions expired overnight and took the extracted features with them.
- A process-kill command run by Claude Code matched Colab's own runtime and wiped both sessions.
- Set up a second Colab account, and moved extraction to the Mac under a 3 GB memory limit.
- **First result, on 118 clips: no gain** (73.2% against 73.6%).

**Found Keshav's `results/android-m6` branch**, two days late. It held the camera-noise finding.

**Submission cleanup started** (`2dbe96c`):
- `outputs/<video_id>/swings.json` in the curveball's format, and `samples/` instructions for fetching the videos.
- **Packaging found a defect:** on short backswings two fixed offsets crossed, putting events out of order on 31 of 422 vivo swings and 52 of 381 iPad swings. Fixed in Kotlin and Swift (`2aee800`).

**Camera diagnostic APK built** (`0755fc4`):
- It records with three different camera stream setups, so one 10-minute test shows which gives a real picture.
- It also fixes the orientation fallback.

## 17 Nov (Tue): results written up, review page, SwingNet on the vivo

**Full retraining on 812 GolfDB clips** (`643d6e3`):
- On the phone's clips: **the new sequence network 77.4%**, v6 with the new layers 74.9%, v6 73.6%.
- Research only, one seed, and the fourth disclosed scoring of the test clips.

**Submission documents:**
- [MVP_STATUS.md](MVP_STATUS.md) rewritten, one row per requirement.
- [TECHNICAL_NOTE.md](TECHNICAL_NOTE.md) written.
- The model comparison updated: the owner's marks are now described as fitting data, and GolfDB as the reference.
- The README rewritten as the front page.

**Review page** (`tools/review.html`):
- Open a `swings.json` and its clips, filter them, play each swing with its 8 events, accept or reject, and export the chosen clips.
- Tested in a browser: the list, the filters and the event jumps.
- Not yet tested: accept/reject, export, or use on a phone.

**SwingNet on the vivo** (Keshav, `results/android-swingnet/NOTES.md`, plugged in, measured):
- 17.0 s a clip.
- All 172 clips done, 0 lost, and the pose rate wasn't lower (6.68 fps).
- Clips arrive every 14 s, so a backlog of 36 clips built up and cleared 9 minutes after the video ended.

**Packaged and uploaded:**
- The vivo SwingNet output, as `outputs/ye40/x_vivo_swingnet`.
- The iPad clips (381) and all the manifests, to Drive.

**Camera test, round 1** (Keshav, `results/android-camtest/NOTES.md`): noise in all three stream setups, so the extra preview stream wasn't the cause. Orientation now right. Pose found swings from the same camera, and the clips' frames are almost all as large as a keyframe, so the vivo's hardware encoder is compressing noise (inferred). Round 2 tests five encoder setups (`c02e48c`).

---

## How the main numbers moved

| Measure | Start | Now | What moved it |
|---|---|---|---|
| Swings matching the iPad, vivo, portrait videos | 0 of 340 (13 Nov) | 304 of 340 (14 Nov) | Upright support |
| GolfDB, shipped app, 8 pose fps | 42.0% | 48.6% | Impact correction for slow pose rates |
| GolfDB, best on-device path | 70.4% (SwingNet) | 73.6% (v6) | Fine-tuned early events, ordering, timing priors |
| GolfDB, research only | – | 77.4% | Sequence network trained on 812 GolfDB clips |
| Address within 2 frames, owner's held-out blind swings | 14 of 56 (SwingNet) | 20 of 56 (v6) | Timing prior |
| Finish within 2 frames, same swings | 7 of 56 | 25 of 56 | Finish prior restored |
| Flagged missed swings found by the new rule (iPad, 7 Nov) | – | 10/10, 22/25, 3/3, 3/3 | Follow-through and wake-up rules |
| Clips lost, all device runs | 14 (iPad, disk full, 6 Nov) | 0 since | Free-space check |

## What we lost, dropped, or got wrong

**Failures that still matter:**
- **The live camera on the vivo** produces noise (found 15 Nov). The diagnostic test is running now.
- **Missed swings in a long session aren't measured.** Nobody has labelled a full session.
- **There's no sun or outdoor heat test.** All heat numbers are from indoors; the worst is 43.0 °C, from the broken camera session.

**Ideas tried and dropped** (each one measured):
- Training on AI-made labels: worse.
- A whole-clip pass, and retraining the image layers: no gain.
- A motion rule for finish: 10 of 106.
- For address and finish, hands-still from pose, the start of the probability plateau, a probability-weighted mean, and a fixed shift: no gain.
- Video stillness for address and finish: no gain.
- Priors refitted on GolfDB's labels: 73.2%, no gain.
- A club detector (GolfPose): no help.
- The first retraining, on 118 clips: no gain.

**Time and data lost:**
- Training ran on the 8 GB Mac twice before moving to Colab (9 Nov).
- Colab sessions expiring overnight lost the extracted GolfDB features (15–16 Nov).
- A process-kill pattern run by Claude Code wiped both Colab sessions (16 Nov). Jobs are now stopped with a STOP file.
- YouTube bot blocks cut the GolfDB training set from 1,050 clips to 812.
- Keshav's M6 results sat unnoticed on a branch for two days.
- The iPad was used for something else during two videos, which had to be rerun (6 Nov).

**Honesty rules we kept:**
- Thresholds were never tuned to improve a reported number.
- Agreement between two devices is never called accuracy.
- Every scoring of GolfDB's test clips is disclosed (four so far).

## Open, as of 17 Nov evening

1. The camera diagnostic, then a camera fix, then a 30-minute unplugged test from a cool start, outdoors.
2. The vivo clips to Drive (they're on Keshav's PC), and a shared Drive link for reviewers.
3. Test the review page's accept, export and save, including on a phone.
4. APK download link, demo recording, and reviewer access for challenge@golfai.in.

## For Claude, after a context reset

- **Branches:** work goes to `results/...` branches, and `main` is fast-forwarded to them. The current one is `results/review-page`.
- **Packaging:** `tools/package_outputs.py`; see [outputs/README.md](../outputs/README.md).
- **Clips on Drive:** `My Drive/golfAI/submission/outputs/`, in the same layout as `outputs/`. Copied with `scratchpad/to_drive.py`, with each upload confirmed through Swift's `ubiquitousItemIsUploaded`.
- **GolfDB research files:** weights and features are in `data/golfdb_head/`, not in git.
- **The owner's rules:**
  - Never commit `data/`, clips or models.
  - No attribution lines in commits.
  - Never send email.
  - Ask before shipping app changes.
  - The owner does no manual labelling.
  - Heavy work goes to Colab.
  - Stop Colab jobs with a STOP file, never by process name.
  - When the owner wants to discuss a problem, discuss it before writing it into the docs.
