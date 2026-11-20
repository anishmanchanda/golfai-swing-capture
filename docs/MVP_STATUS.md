# Status against the brief (17 Nov)

One row per requirement in [REQUIREMENTS.md](REQUIREMENTS.md) and the curveball pack. Every number links to the file it comes from, and says whether it is **measured** or **inferred**. Device agreement is not accuracy: where two devices match, that only shows they run the same rule.

Accuracy evidence comes from GolfDB's hand labels (`results/golfdb/`). The owner's own marks on our range videos were used to fit the event offsets, priors and the SwingNet fine-tune, so they are fitting data, not proof.

## The short version

- **Works from a video file on the target phone (vivo V2040, mid-range):** 5 range sessions played at normal speed, 422 clips, 0 lost, all 8 events per swing, upload queue survives a 5-minute outage.
- **Fails with the live camera on that phone.** The one 30-minute camera session produced unreadable clips and found 1 swing. Battery and heat over those 30 minutes were fine (20% used, 43.0 °C peak, no throttling). A diagnostic build is ready; the cause is not found yet.
- **Event timing on GolfDB:** the shipped app gets 48.6% within GolfDB's tolerance; the optional on-device SwingNet path gets 73.6%. Address and finish are the weak events for every method.
- **Not measured:** how many swings the app misses in a long session.

## Must-dos

| ID | Requirement | State | Evidence | Gap |
|---|---|---|---|---|
| M1 | Records a range session continuously from a phone on a stand | **Works on the vivo (GPU relay) and an iPhone XR** | vivo V2040, `gl` camera path, 30.1 min filming a laptop playing a range video: 73 clips, 0 lost, real upright pictures (`results/android-gl-heat/NOTES.md`, 21 Nov). iPhone XR (2018), live camera, 32.5 min filming a screen playing the whole johnnydtl29 session: 42 clips, 0 lost; 42 of the 43 swings the video-file run found, the only one missed being a club lift ([live_johnnydtl29](../results/iphone_xr/live_johnnydtl29/NOTES.md)). The vivo's direct camera-to-encoder path saves noise (`results/android-m6`, rounds 1–3) | Both filmed a screen indoors, plugged in, not a real range. On the vivo the GPU relay is the `gl` test mode, not yet the app's default |
| M2 | Detects swings on the phone as they happen, keeps only the clips | **Works from video files** | vivo: 5 sessions, 422 clips, 0 lost (`results/android-curveball/NOTES.md`). iPad Air 4: 4 sessions, 381 clips, 0 lost (`results/ipad_v5/NOTES.md`). iPhone XR (2018): 2 sessions, 211 clips, 0 lost, nearly the same swings as the iPad (`results/iphone_xr/NOTES.md`). Detection runs on the device; only clips and the result file leave it | Same as M1 for the live camera. In the vivo camera session the orientation was probably wrong (inferred), so pose saw the golfer sideways |
| M3 | Never misses the start of a swing | **Works from video files** | Every vivo clip starts at least 750 ms before the rule's address (measured). The clip starts on a keyframe, so the median lead is 3 to 4 s | Not checked against labelled addresses on range videos. Unverified with the live camera |
| M4 | 8 events, camera view, handedness | **All present; accuracy measured on GolfDB** | All 8 events for every swing in `swings.json`. GolfDB real-time test clips, rule's clips at 8 pose fps: 48.6% of events within GolfDB's tolerance (`results/golfdb/README.md`). View: right on 116 of 118 face-on and down-the-line clips where the rule answers; no answer on 22 of 80 down-the-line clips | Handedness not measured against labels. Toe-up, address and finish are weak (25 to 31%). The optional SwingNet path does better (next section) |
| M5 | Uploads only clips, keeps working when the network drops | **Done on the vivo** | Server down for 5 min: queue rose to 13 and drained to 0; all 42 clips arrived byte-identical; 55.8 MB uploaded against a 199.9 MB video (`results/android-m6/NOTES.md`, measured) | Plain HTTP to a local mock server; a real server needs HTTPS |
| M6 | 30 min on a mid-range phone without overheating; report fps, battery, upload vs full video | **Done on an iPhone XR; vivo unplugged run pending** | iPhone XR (2018, battery at 79% capacity per iOS), live camera, **unplugged**, 29.6 min: battery 95% → 80%, 13.7 pose fps, 43 clips, 0 lost, every real swing of the file run captured; iOS thermal state fair from 3.5 min, serious from 25.5 min, no slowdown in pose time (38 → 34 ms a run); clips 10.4% of the video ([live_unplugged](../results/iphone_xr/live_unplugged_johnnydtl29/NOTES.md)). vivo, GPU relay, 30 min plugged in: 73 clips, 0 lost, battery temperature 45.2 °C at the end, `thermal_status` none (`results/android-gl-heat`) | Filmed a screen indoors with airplane mode on. The iPhone app doesn't upload, so upload vs full video comes from the vivo (M5). **No test in sun.** The vivo's unplugged run with good clips is still to do |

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
| P2 | Fed into a real phone at normal speed | **Done** | All 5 on the vivo; 4 on the iPad; 2 on an iPhone XR |
| P3 | Start, end and 8 events of every swing marked by hand | **Partial** | Not done for whole sessions. The owner marked 60 random clips blind and reviewed clips and leftovers by eye; those marks fitted the offsets. GolfDB's 350 hand-labelled test clips are the accuracy reference |
| P4 | Swings captured and missed, false clips, timing error, fps, battery, temperature | **Partial** | False clips: 1 of 60 random clips was not a swing (owner, blind); 6 of 37 short-finish swings were not swings. Timing error: GolfDB. Device numbers: vivo and iPad. **Missed swings: not measured** |
| P5 | Event timing on GolfDB's test clips | **Done** | [results/golfdb/README.md](../results/golfdb/README.md), at GolfDB's tolerance and within ±100 ms |

## Deliverables

| ID | Requirement | State | Gap |
|---|---|---|---|
| R1 | Installable app | Debug APK builds from source. Android and iOS (iOS needs Xcode and a signing team) | A download link for the APK isn't published yet |
| R2 | Viewer with results drawn on the video | [tools/viewer.html](../tools/viewer.html) reads a session video and `result.json`: timeline, event table, badge | Doesn't read the new `swings.json`; [tools/review.html](../tools/review.html) does, and plays each clip with its events (seek checked in a browser) |
| R3 | Clear code, honesty, setup someone can follow | README, this file, [TECHNICAL_NOTE.md](TECHNICAL_NOTE.md); 60 shared unit tests pass | — |
| R4 | Tools and models used, and what we added | README and [MODEL_COMPARISON.md](MODEL_COMPARISON.md) | — |

## Curveball (JSON output pack)

| Item | State |
|---|---|
| `outputs/<video_id>/swings.json` in the `swing_manifest` envelope, all 8 events per swing | **Done** for the 5 vivo runs and 4 iPad runs ([outputs/README.md](../outputs/README.md)) |
| Missing values as null with a reason; custom fields prefixed `x_` | Done |
| `samples/` retrieval instructions | Done |
| Clips beside the manifests | **Not yet**: too large for git; Drive link to be added |
| Mobile-friendly interface to inspect, select and export clips | **Built, partly tested**: [tools/review.html](../tools/review.html), one page with no install. Opens a `swings.json` and its clips; filters, per-swing video with the 8 events, jump to an event, accept or reject, then export the picked clips (share sheet on phones) and save a `.reviewed.json`. Tested in a browser at phone width: list, filters and event jumps (Impact on ye40 swing 2 lands on frame 67, as in the manifest). **Not tested:** accept/reject, export, save, and on a real phone. On Android 11+ a browser can't open the app's own folder, so clips must be copied out first |
| Unedited demo recording | Not done |
| Reviewer access for challenge@golfai.in | Not done |

## Bonuses

| ID | Bonus | State |
|---|---|---|
| B1 | Instant replay | Not built |
| B2 | Shot or practice swing | Not built; `type` is null with a reason. The owner's check found most short-finish swings are practice swings, so it matters |
| B3 | Tempo | `x_tempo` on every swing |
| B4 | Android and iPhone | Both. The Swift rule gives exactly the same swings and times as Kotlin on the same pose ([PHONE_CURVEBALL.md](PHONE_CURVEBALL.md)). Also run on an iPhone XR: 43 of 43 and 167 of 168 swings shared with the iPad; iOS thermal state reached "serious" while charging ([iphone_xr](../results/iphone_xr/NOTES.md)) |

## Open, in order

1. Live camera clips on the vivo (M1, M6): Keshav's 10-minute diagnostic test, then a fix, then the 30-minute heat test again from a cool start.
2. SwingNet on the vivo: done plugged in (17 s a clip). Battery and unplugged heat with SwingNet are not measured.
3. Test the review page's accept, export and save, and on a phone; APK link (R1), clips Drive link.
4. Demo recording and reviewer access.

Older status notes (emulator results of 6 Nov, swing rule history) are in git history and [DETECTOR_V2.md](DETECTOR_V2.md).
