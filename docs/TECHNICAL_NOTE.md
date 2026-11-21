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

Each clip and the result file are copied into a queue folder on disk and sent with HTTP PUT, so repeating an upload overwrites instead of duplicating. The queue survives the network dropping and the app being killed. Only clips and result files are ever sent.

### Output

Each session writes `result.json` (the brief's format) and `swings.json` (the curveball's `swing_manifest`, with all 8 events, frame numbers, status and nulls with a reason). [`tools/package_outputs.py`](../tools/package_outputs.py) puts device runs into the submission layout, `outputs/<video_id>/`. The field mapping is in [outputs/README.md](../outputs/README.md).

## 2. Results

### On real devices, from video files (measured)

Each test video was played through the app at normal speed in place of the camera, as the brief asks.

| Device | Sessions | Clips | Lost clips | Pose rate | Notes |
|---|---|---|---|---|---|
| vivo V2040 (Qualcomm SM7150, 8 GB, Android 13) | 5, 2.3 hours | 422 | 0 | 6.2 to 8.4 fps | Plugged in; peak 36.6 °C, no throttling ([NOTES](../results/android-curveball/NOTES.md)) |
| iPad Air 4 | 4, 2 hours | 381 | 0 | 10.7 to 14.8 fps | Plugged in; thermal state nominal ([NOTES](../results/ipad_v5/NOTES.md)) |

**Upload with the network down (vivo):** with the server off for 5 minutes, the queue rose to 13 files and drained to 0 after the restart. All 42 clips arrived byte-identical. 55.8 MB was uploaded against a 199.9 MB video, 28% ([NOTES](../results/android-m6/NOTES.md)).

### With the live camera (measured): not working on the vivo

The 30-minute heat test on the vivo (unplugged, upright, live camera) ran 32.5 minutes:
- Battery went from 98% to 78%, temperature from 33.9 to 43.0 °C, and there was no thermal throttling. 7.4 pose fps, 0 clips lost.
- **Every camera clip decoded to grey and green noise**, and the session found only 1 swing. Its clip carries no rotation tag, which suggests the app took the upright phone for landscape (inferred).
- Clips cut from video files on the same phone play correctly, so the fault is in live camera recording.
- Short camera tests on a Samsung A51 and an iPhone 15 (6 Nov) gave playable, upright clips.

The cause isn't found. A diagnostic build records with three different camera stream setups, so a 10-minute test can show which works ([archive/CAMERA_CLIP_TEST.md](archive/CAMERA_CLIP_TEST.md)). That build also changes the orientation fallback. Neither has run on a phone yet.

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

- **Live camera on the vivo fails** (above). This is the biggest open problem.
- **Missed swings aren't measured.** No session has been labelled swing by swing, so recall in a long session is unknown.
- **No shot or practice detection.** `type` is null with a reason; body pose can't see the ball.
- **No outdoor heat test.** Every heat number is indoors. The live-camera session reached 43.0 °C indoors without SwingNet; how hot the phone gets in sun at a range, and whether it throttles, is not measured.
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
