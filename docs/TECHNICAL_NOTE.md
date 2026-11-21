# Technical note: Swing Capture (Lane 1A)

Team Notfound. A phone on a stand films a whole range session, finds each swing on the phone as it happens, keeps a short clip of each with its 8 event times, and uploads only those clips. This note explains how it works, what we built ourselves, and what we measured. Requirement-by-requirement status is in [MVP_STATUS.md](MVP_STATUS.md).

## 1. How it works

```text
camera ──► encoder (H.264, 1080p30, keyframe every 1 s) ──► rolling buffer of encoded frames (11 s)
   │                                                               │
   └──► small frames (960×540) ──► motion gate ──► pose ──► swing rule ──► clip cut from the buffer
                                                                          │
                                       swings.json + result.json ◄────────┤
                                                                          ▼
                                                       upload queue on disk ──► server
```

**One codebase for the logic.** The swing rule, rolling buffer, pose scheduling, event times, result files and upload queue are plain Kotlin in `shared/`, with unit tests (60 pass). The Android app (`app/`) adds Camera2, MediaCodec and MediaPipe. The iOS port (`ios/`) is the same logic in Swift with Apple Vision. On the same pose input, the Swift rule gives exactly the same swings and event times as the Kotlin rule (measured, [PHONE_CURVEBALL.md](PHONE_CURVEBALL.md)).

### Never missing the start (M3)

- The camera feeds the hardware encoder directly. The app keeps the last 11 seconds of **encoded** frames in memory (a few MB), not raw frames.
- When the rule finds a swing, the clip is cut from that buffer, starting at the last keyframe at least 750 ms before the rule's address. Nothing is re-encoded, so cutting a clip costs almost nothing.
- If a swing's start has already left the buffer, the clip is refused and counted as lost rather than saved late. The buffer length is checked at startup against the longest swing the rule accepts.

### Light by default, full rate when needed

- A motion gate compares tiny greyscale frames, which costs almost nothing.
- Pose runs at a low rate while the scene is still, and at full rate during movement or a swing. It never stops completely, because the rule needs to see the still address.
- Pose sees only the hitting area the user marks, so a caddie or the next bay can't be picked up.

### The swing rule

Six body joints per frame (both wrists, shoulders and hips), measured in torso lengths so distance to the camera doesn't matter.

- **Address:** the hands settle low and still.
- **Top:** the hands' highest point, after a rise of at least half a torso within 1.5 s.
- **Impact:** the hands come back down to address height fast enough to be a swing, or reverse sharply. At low pose rates the time is corrected for the frame gap, because impact usually falls between pose frames.
- **The swing must end like one:** the hands rise again after impact. A swing that stops short still counts if its backswing was high enough. Most of these turned out to be practice swings.

The rule's thresholds are in `shared/.../Settings.kt`. They were set on development videos, and none was changed to improve a reported number.

### The 8 events

The rule finds address, top and impact. The other times are fixed offsets from those three: address −266 ms, toe-up = address + 167 ms, mid-backswing = top − 240 ms, mid-downswing = impact − 66 ms, impact + 33 ms, mid-follow-through = impact + 114 ms, finish = impact + 674 ms. The offsets were fitted on the owner's marks on our development videos. Each event's `conf` is the share of 56 held-out swings where that event fell within 2 frames of one person's mark, the same for every swing. GolfDB's labels are the accuracy reference (section 2).

On a short backswing two offsets can cross, so the 8 events are kept in order around the rule's own top, and inside the clip. A moved event is marked `x_moved` in the output.

### Camera view and handedness

From the pose at address and top: how wide the shoulders look gives face-on or down the line, and which way the hands go on the backswing gives right- or left-handed. When the evidence is in between, the field is null with a reason instead of a guess.

### Upload (M5)

Each clip and the result file are copied into a queue folder on disk and sent with HTTP PUT, so repeating an upload overwrites instead of duplicating. The queue survives the network dropping and the app being killed. Only clips and result files are ever sent. Upload is in the Android app only, and has been tested against a stand-in server on a laptop (`tools/mock_server.py`) over plain HTTP; we don't have GolfAI's server. The iPhone app keeps its clips on the phone.

### The app

The iPhone app (21 Nov) is what the demo shows. Before Start, a pill reads "Looking for the golfer…" until pose sees the whole body, and the golfer can drag a box to mark the hitting area. Orientation follows how the phone is held when Start is pressed. During a session, a status bar shows time, swings, battery and a heat dot, a strip lights up through address, backswing, top, downswing and finish from the rule's live state, and each saved swing gets a card with its tempo and a looping 0.5× instant replay. Stop shows a session summary.

Swiping up opens the sessions page: every session, a grid of swings with a frame at impact, and a page per swing that plays the clip with its 8 events on a timeline (SwingNet's times where the phone has them, the rule's otherwise), jumps to each event's exact frame, steps frame by frame, and plays at 0.25× to 1×. Swiping left and right moves between swings; swiping up opens coach tools (line, shaft line, angle in degrees, circle) that stay on while the clip plays, and an 8-frame sequence poster to save or share. Swings can be kept, discarded or starred, and short-finish swings are grouped at the end as Unsure. None of this changes the swing rule or the result files; choices and drawings go in a separate `review.json`.

The Android app has the same capture pipeline with simpler screens; a matching redesign is on the `ui-android-fix` branch and hasn't been checked on a phone yet. `tools/review.html` offers the same review in a laptop browser.

### Output

Each session writes `result.json` (the brief's format) and `swings.json` (the curveball's `swing_manifest`, with all 8 events, frame numbers, status and nulls with a reason). [`tools/package_outputs.py`](../tools/package_outputs.py) puts device runs into the submission layout, `outputs/<video_id>/`. The field mapping is in [outputs/README.md](../outputs/README.md).

## 2. Results

### On real devices, from video files (measured)

Each test video was played through the app at normal speed in place of the camera, as the brief asks.

| Device | Sessions | Clips | Lost clips | Pose rate | Notes |
|---|---|---|---|---|---|
| vivo V2040 (mid-range, Snapdragon SM7150, Android 13, about 2020) | 5, 2.3 hours | 422 | 0 | 6.2 to 8.4 fps | Plugged in; peak 36.6 °C, no throttling ([NOTES](../results/android-curveball/NOTES.md)) |
| Samsung Galaxy S21 FE (Snapdragon 888, Android 16, 2022) | 5, 2.3 hours | 422 | 0 | 7.6 to 14.3 fps | Plugged in; battery at most 32.9 °C, no throttling; on johnnyfo29 exactly the vivo's 87 swings ([NOTES](../results/android-s21fe/NOTES.md)) |
| iPhone XR (2018, battery at 79%) | 2 | 211 | 0 | 8.9 to 12.6 fps | Plugged in; 43 of 43 and 167 of 168 swings shared with the iPad ([NOTES](../results/iphone_xr/NOTES.md)) |
| iPad Air 4 (2020) | 4, 2 hours | 381 | 0 | 10.7 to 14.8 fps | Plugged in; thermal state nominal ([NOTES](../results/ipad_v5/NOTES.md)) |

Android runs pose (MediaPipe) on the phone's CPU, and the Apple devices use their Neural Engine through Vision, which is most of the speed gap (inferred). The lower rate didn't cost the Android phones swings in these runs. Device agreement is not accuracy.

**Upload with the network down (vivo):** with the server off for 5 minutes, the queue rose to 13 files and drained to 0 after the restart. All 42 clips arrived byte-identical. 55.8 MB was uploaded against a 199.9 MB video, 28% ([NOTES](../results/android-m6/NOTES.md)).

### With the live camera (measured)

All live runs filmed a screen playing a real range session indoors; none was at a range.

- **vivo:** its direct camera-to-encoder path saved clips that decode to noise. Passing the camera frames through the GPU (an OpenGL relay to the encoder) fixed it, and that path is now the default. Plugged in for 30.1 min: 73 clips, 0 lost, upright, 45.2 °C, no throttling ([NOTES](../results/android-gl-heat/NOTES.md)). Unplugged from a cool start: at 30 min, battery 84% → 62% and 44.6 °C, `thermal_status` none, 5.8 pose runs a second; the run went on to 72 min and peaked at 45.6 °C, still none; 70 clips, 0 lost. Pose skipped 61% of camera frames ([NOTES](../results/android-unplugged30/NOTES.md)).
- **iPhone XR:** plugged in, 32.5 min of johnnydtl29: 42 clips, 0 lost, 13.6 pose runs a second; 42 of the 43 swings the video-file run found, the 43rd being a club lift ([NOTES](../results/iphone_xr/live_johnnydtl29/NOTES.md)). Unplugged for 29.6 min: battery 95% → 80%, 43 clips, 0 lost, thermal state serious from 25.5 min with no slowdown in pose time (38 → 34 ms a run) ([NOTES](../results/iphone_xr/live_unplugged_johnnydtl29/NOTES.md)). On ye40, a lower-quality video: 161 clips, 0 lost, every full swing of the file run captured; the misses were 6 short-finish clips and 1 non-swing ([NOTES](../results/iphone_xr/live_ye40/NOTES.md)).
- **Samsung S21 FE:** the direct path gives a real upright 1080p picture; no long live run yet.

### Event timing on GolfDB (P5, measured)

GolfDB's 191 real-time test clips, scored with GolfDB's own tolerance, on the clips our rule cuts with pose at 8 fps (the vivo's rate). Full tables: [results/golfdb/README.md](../results/golfdb/README.md).

| Events from | Runs | All 8 events | Address | Finish | Address within ±100 ms | Finish within ±100 ms |
|---|---|---|---|---|---|---|
| **Rule + fixed offsets (ships)** | Live on the phone | **48.6%** | 25% | 31% | 43% | 50% |
| SwingNet v6 (optional) | On each saved clip, on the device | 73.6% | 32% | 27% | 49% | 38% |

- The rule finds a swing overlapping the labelled window on 188 of 191 clips.
- Address and finish are weak for every method. Both are held poses, so many frames look equally right. GolfAI's 16 Nov reply asks for the ±100 ms measure beside the standard one for this reason.
- The offsets' numbers were computed before the 17 Nov event-ordering change, which affects 7% of swings.

## 3. What we added on top of SwingNet

The comparison GolfAI asked for, with accuracy, phone speed and licences, is [MODEL_COMPARISON.md](MODEL_COMPARISON.md). In short:

- **v6:** SwingNet run on our own rule's clips, cropped around the golfer from pose; our fine-tuned sequence layers for the first three events; events forced into order; a timing prior on address and finish. 73.6% against SwingNet's 70.4% on the same clips.
- **On the phone:** SwingNet's image layers converted to LiteRT (Android) and Core ML (iOS), with the sequence layers and v6 decoding rewritten in Kotlin and Swift. They match PyTorch to within 1e-4 and pick the same frames. On the iPad: 8.2 s a clip, with live detection undisturbed (same 169 swings, 0 lost). On the vivo (ye40, plugged in): 17.0 s a clip, all 172 clips done, 0 lost, pose rate not lower; clips arrive every 14 s, so 36 were still waiting at the video's end and were done 9 minutes later ([NOTES](../results/android-swingnet/NOTES.md)).
- **A new sequence network trained on GolfDB's training clips** (research only, Mac and Colab): 77.4% on the same clips, against v6's 73.6%. It's one training run with one seed, it's the fourth time the test clips were scored (each disclosed), and it isn't on a phone.

## 4. Limits

- **No range test.** Every live run filmed a screen indoors; none was outdoors with a real golfer.
- **Platform gaps.** Upload is Android-only; the sessions page, instant replay and coach tools are iPhone-only so far.
- **Missed swings aren't measured.** No session has been labelled swing by swing, so recall in a long session is unknown.
- **No shot or practice detection.** `type` is null with a reason; body pose can't see the ball.
- **No outdoor heat test.** Every heat number is indoors. The vivo's live camera reached 44.6 °C at 30 minutes unplugged without throttling; how hot a phone gets in sun at a range, and whether it throttles, is not measured.
- **No audio.** Impact comes from pose alone.
- **Clips start on a keyframe,** so they usually start 3 to 4 s before address rather than the 750 ms asked for.
- **Confidence is a score, not a probability.** It isn't calibrated.
- **SwingNet and GolfDB are CC BY-NC 4.0.** The shipped path (rule + offsets) doesn't depend on them: without the model files the app builds and runs on the rule alone.

## 5. Tools, models and data

| Item | Use | Licence |
|---|---|---|
| MediaPipe Pose Landmarker Lite | Body pose on Android | Apache 2.0 (Google's model card) |
| Apple Vision body pose | Body pose on iOS | Part of iOS |
| SwingNet (McNally et al., 2019) and its weights | Optional event timing; research baseline | CC BY-NC 4.0 |
| GolfDB | Accuracy reference (test split); training data for the research network | CC BY-NC 4.0 |
| LiteRT, Core ML | Running SwingNet's image layers on the phone | Part of the platforms |
| PyTorch, OpenCV, yt-dlp | Laptop and Colab tools only | Open source |
| Claude Code | Used to write most of the code and documents | — |

Test videos are public YouTube range sessions, fetched as described in [samples/README.md](../samples/README.md). No video is committed.
