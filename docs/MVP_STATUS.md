# Status against the brief (17 Nov)

One row per requirement in [REQUIREMENTS.md](REQUIREMENTS.md) and the curveball pack. Every number links to the file it comes from, and says whether it is **measured** or **inferred**. Device agreement is not accuracy: where two devices match, that only shows they run the same rule.

Accuracy evidence comes from GolfDB's hand labels (`results/golfdb/`). The owner's own marks on our range videos were used to fit the event offsets, priors and the SwingNet fine-tune, so they are fitting data, not proof.

## The short version

- **Works from a video file on the target phone (vivo V2040, mid-range):** 5 range sessions played at normal speed, 422 clips, 0 lost, all 8 events per swing, upload queue survives a 5-minute outage.
- **Live camera works on the vivo** through a GPU relay, now the default: 30 min plugged in, 73 clips, 0 lost; unplugged, 70 clips, 0 lost, 22% battery and 44.6 °C at 30 min, no throttling. The phone's direct camera-to-encoder path had saved noise. Also works on an iPhone XR (2018), plugged and unplugged.
- **Three phones and an iPad, all from video files, 0 clips lost anywhere:** vivo V2040, Samsung Galaxy S21 FE, iPhone XR, iPad Air 4.
- **Event timing on GolfDB:** the shipped app gets 48.6% within GolfDB's tolerance; the optional on-device SwingNet path gets 73.6%. Address and finish are the weak events for every method.
- **Not measured:** how many swings the app misses in a long session.

## Devices

All four are older or mid-range, which is the point: none is a current flagship. Ages are from the model names (inferred); every result is measured.

| Device | Class and age | Pose | Pose runs a second, video files | Clips saved | Lost |
|---|---|---|---|---|---|
| vivo V2040 | Mid-range, Snapdragon SM7150, about 2020 | MediaPipe on the CPU | 6.2–6.5 (8.4 on the 60 fps video) | 422 | 0 |
| Samsung Galaxy S21 FE | Upper mid-range, Snapdragon 888, 2022 | MediaPipe on the CPU | 7.6–8.4 (14.3) | 422 | 0 |
| iPhone XR | 2018, battery at 79% | Apple Vision, Neural Engine | 8.9–12.6 | 211 | 0 |
| iPad Air 4 | 2020 | Apple Vision, Neural Engine | 10.7–14.8 | 381 | 0 |

- The Android phones run pose on the CPU; the Apple devices use their built-in AI chip, which is most of the speed gap (inferred). A GPU or NPU pose delegate on Android is the obvious next step and wasn't tried.
- Pose runs a second are averages: the app drops to 5 a second when nothing moves, to save battery, and speeds up for movement. The detector's 5-a-second floor held on every device.
- The lower rate didn't cost the Android phones swings: on johnnyfo29 the vivo and the S21 FE found exactly the same 87 swings, and the S21 FE matched the iPad on 42 of 43 on johnnydtl29 ([android-s21fe](../results/android-s21fe/NOTES.md)). That is device agreement, not accuracy.
- The S21 FE stayed at thermal status "none" through 137 min of video runs, battery at most 32.9 °C (plugged in).

## Must-dos

| ID | Requirement | State | Evidence | Gap |
|---|---|---|---|---|
| M1 | Records a range session continuously from a phone on a stand | **Works on the vivo (GPU relay) and an iPhone XR** | vivo V2040, `gl` camera path, 30.1 min filming a laptop playing a range video: 73 clips, 0 lost, real upright pictures (`results/android-gl-heat/NOTES.md`, 21 Nov). iPhone XR (2018), live camera, 32.5 min filming a screen playing the whole johnnydtl29 session: 42 clips, 0 lost; 42 of the 43 swings the video-file run found, the only one missed being a club lift ([live_johnnydtl29](../results/iphone_xr/live_johnnydtl29/NOTES.md)). The vivo's direct camera-to-encoder path saves noise (`results/android-m6`, rounds 1–3) | Both filmed a screen indoors, not a real range. The GPU relay is now the vivo app's default (`gl`). The S21 FE's direct camera path gives a real upright picture (`results/android-s21fe`); a long live run on it isn't done |
| M2 | Detects swings on the phone as they happen, keeps only the clips | **Works from video files** | vivo: 5 sessions, 422 clips, 0 lost (`results/android-curveball/NOTES.md`). iPad Air 4: 4 sessions, 381 clips, 0 lost (`results/ipad_v5/NOTES.md`). iPhone XR (2018): 2 sessions, 211 clips, 0 lost, nearly the same swings as the iPad (`results/iphone_xr/NOTES.md`). Samsung Galaxy S21 FE: 5 sessions, 422 clips, 0 lost (`results/android-s21fe/NOTES.md`). Detection runs on the device; only clips and the result file leave it | Same as M1 for the live camera. In the vivo camera session the orientation was probably wrong (inferred), so pose saw the golfer sideways |
| M3 | Never misses the start of a swing | **Works from video files** | Every vivo clip starts at least 750 ms before the rule's address (measured). The clip starts on a keyframe, so the median lead is 3 to 4 s | Not checked against labelled addresses on range videos. Unverified with the live camera |
| M4 | 8 events, camera view, handedness | **All present; accuracy measured on GolfDB** | All 8 events for every swing in `swings.json`. GolfDB real-time test clips, rule's clips at 8 pose fps: 48.6% of events within GolfDB's tolerance (`results/golfdb/README.md`). View: right on 116 of 118 face-on and down-the-line clips where the rule answers; no answer on 22 of 80 down-the-line clips | Handedness not measured against labels. Toe-up, address and finish are weak (25 to 31%). The optional SwingNet path does better (next section) |
| M5 | Uploads only clips, keeps working when the network drops | **Done on the vivo** | Server down for 5 min: queue rose to 13 and drained to 0; all 42 clips arrived byte-identical; 55.8 MB uploaded against a 199.9 MB video (`results/android-m6/NOTES.md`, measured) | Plain HTTP to a local mock server; a real server needs HTTPS |
| M6 | 30 min on a mid-range phone without overheating; report fps, battery, upload vs full video | **Done on the vivo and an iPhone XR** | iPhone XR (2018, battery at 79% capacity per iOS), live camera, **unplugged**, 29.6 min: battery 95% → 80%, 13.7 pose fps, 43 clips, 0 lost, every real swing of the file run captured; iOS thermal state fair from 3.5 min, serious from 25.5 min, no slowdown in pose time (38 → 34 ms a run); clips 10.4% of the video ([live_unplugged](../results/iphone_xr/live_unplugged_johnnydtl29/NOTES.md)). vivo (mid-range), GPU relay, **unplugged** from a cool start: at 30 min battery 84% → 62%, 44.6 °C, `thermal_status` none, 5.8 pose runs a second; it ran on to 72 min (Stop was forgotten) and peaked at 45.6 °C, still none; 70 clips, 0 lost, upright ([android-unplugged30](../results/android-unplugged30/NOTES.md)). Plugged in: 73 clips, 0 lost, 45.2 °C (`results/android-gl-heat`) | Both filmed a screen indoors. The iPhone app doesn't upload, so upload vs full video comes from the vivo (M5). **No test in sun.** On the vivo's live camera, 61% of frames were skipped by pose; clips aren't affected, but pose is sparse (measured: 75,825 of 123,779) |

## Event timing paths

| Path | Where it runs | GolfDB, phone's clips (8 fps pose) | State |
|---|---|---|---|
| Rule + fixed offsets | Every build, live on the phone | 48.6% | **Ships** |
| SwingNet v6 on each saved clip | Android and iOS builds that include the model files; written as `x_swingnet` | 73.6% | Run on the iPad (8.2 s a clip, same 169 swings, `results/ipad_swingnet/NOTES.md`). vivo, ye40, plugged in: 17.0 s a clip, all 172 clips done, 0 lost, pose rate not lower; a 36-clip backlog at the video's end, cleared in 9 min (`results/android-swingnet/NOTES.md`, measured) |
| New sequence network trained on GolfDB | Mac and Colab only | 77.4% | Research result. Fourth disclosed scoring of the test clips, one seed. Not on any phone |

Both SwingNet-based paths use CC BY-NC 4.0 weights, so they are research baselines (GolfAI's reply, 16 Nov). Details: [MODEL_COMPARISON.md](MODEL_COMPARISON.md).

The offsets' 48.6% and the ±100 ms table were computed before the 17 Nov change that keeps the 8 events in order. That change moves an event only on the 7% of swings where two offsets crossed.

## Required proof

| ID | Requirement | State | Evidence |
|---|---|---|---|
| P1 | 5+ long range sessions, different golfers and views | **Done** | lefty16 (left-handed), johnnydtl29 and johnnyfo29 (down the line), ye40 (face-on), adam22 (backlit), plus 5 used for development. [samples/README.md](../samples/README.md) |
| P2 | Fed into a real phone at normal speed | **Done** | All 5 on the vivo and on a Samsung Galaxy S21 FE; 4 on the iPad; 2 on an iPhone XR |
| P3 | Start, end and 8 events of every swing marked by hand | **Partial** | Not done for whole sessions. The owner marked 60 random clips blind and reviewed clips and leftovers by eye; those marks fitted the offsets. GolfDB's 350 hand-labelled test clips are the accuracy reference |
| P4 | Swings captured and missed, false clips, timing error, fps, battery, temperature | **Partial** | False clips: 1 of 60 random clips was not a swing (owner, blind); 6 of 37 short-finish swings were not swings. Timing error: GolfDB. Device numbers: vivo, S21 FE, iPad, iPhone XR. **Missed swings: not measured** |
| P5 | Event timing on GolfDB's test clips | **Done** | [results/golfdb/README.md](../results/golfdb/README.md), at GolfDB's tolerance and within ±100 ms |

## Deliverables

| ID | Requirement | State | Gap |
|---|---|---|---|
| R1 | Installable app | Debug APK builds from source. Android and iOS (iOS needs Xcode and a signing team) | APKs are on the repository's `test-apks` release (the repository is private; reviewers are given access) and in the Drive APK folder |
| R2 | Viewer with results drawn on the video | **In the iPhone app** (21 Nov): a sessions page (swipe up) lists every session and its swings; each swing plays with its 8 events on a timeline, jumps to each event's frame, steps frame by frame at 0.25–1×, and takes drawings (line, shaft line, angle in degrees, circle) that stay on while it plays. [tools/review.html](../tools/review.html) does the same in a browser | Android app has no sessions page yet. The iPhone pages were used on the XR and iPad by the owner; a crash on iOS 18 when opening a swing was found and fixed |
| R3 | Clear code, honesty, setup someone can follow | README, this file, [TECHNICAL_NOTE.md](TECHNICAL_NOTE.md); 60 shared unit tests pass | — |
| R4 | Tools and models used, and what we added | README and [MODEL_COMPARISON.md](MODEL_COMPARISON.md) | — |

## Curveball (JSON output pack)

| Item | State |
|---|---|
| `outputs/<video_id>/swings.json` in the `swing_manifest` envelope, all 8 events per swing | **Done** for the 5 vivo runs and 4 iPad runs ([outputs/README.md](../outputs/README.md)) |
| Missing values as null with a reason; custom fields prefixed `x_` | Done |
| `samples/` retrieval instructions | Done |
| Clips beside the manifests | **Not yet**: too large for git; Drive link to be added |
| Mobile-friendly interface to inspect, select and export clips | **Built in the iPhone app** (21 Nov): keep, discard and star on each swing, filters on the swing grid, an 8-frame sequence poster, and share for a clip or poster; choices and drawings are saved in the session's `review.json`. Also **built, partly tested**: [tools/review.html](../tools/review.html), one page with no install. Opens a `swings.json` and its clips; filters, per-swing video with the 8 events, jump to an event, accept or reject, then export the picked clips (share sheet on phones) and save a `.reviewed.json`. Tested in a browser at phone width: list, filters and event jumps (Impact on ye40 swing 2 lands on frame 67, as in the manifest). **Not tested:** accept/reject, export, save, and on a real phone. On Android 11+ a browser can't open the app's own folder, so clips must be copied out first |
| Unedited demo recording | Not done |
| Reviewer access for challenge@golfai.in | Not done |

## Bonuses

| ID | Bonus | State |
|---|---|---|
| B1 | Instant replay | **Built on the iPhone app** (21 Nov): the moment a swing is saved, a card shows "Swing N saved" with its tempo, and the clip loops at 0.5× in a corner for about 6 s. Used on the iPad and the XR by the owner. Not on Android |
| B2 | Shot or practice swing | Not built; `type` is null with a reason. The owner's check found most short-finish swings are practice swings, so it matters. The iPhone sessions page puts short-finish swings in a separate Unsure section, which is as far as we go |
| B3 | Tempo | `x_tempo` on every swing, shown on the saved-swing card, the session summary and each swing on the iPhone. It runs about 1.3 : 1 rather than golf's usual 3 : 1 because the rule's address is late (see M4) |
| B4 | Android and iPhone | Both. The Swift rule gives exactly the same swings and times as Kotlin on the same pose ([PHONE_CURVEBALL.md](PHONE_CURVEBALL.md)). Android runs on two phones from different makers (vivo, Samsung) with 0 clips lost. Also run on an iPhone XR: 43 of 43 and 167 of 168 swings shared with the iPad; iOS thermal state reached "serious" while charging ([iphone_xr](../results/iphone_xr/NOTES.md)) |

## Open, in order

1. The new Android UI (branch `ui-android-fix`) is waiting for an on-phone check; `main` has the older Android screens.
2. The sessions page, instant replay and upload on both platforms: today the first two are iPhone-only and upload is Android-only.
3. A test at a real range in sunlight; a long live-camera run on the S21 FE; a GPU pose delegate on Android (not tried).
4. SwingNet on the vivo unplugged: battery and heat with SwingNet aren't measured.

Older status notes (emulator results of 6 Nov, swing rule history) are in git history and [DETECTOR_V2.md](DETECTOR_V2.md).
