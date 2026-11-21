# Swing Capture: GolfAI Challenge 1, Lane 1A

Team Notfound. A phone on a stand films a range session, finds each swing on the phone as it happens, saves a short clip of it with all 8 event times, and uploads only the clips. Android (Kotlin) and iPhone/iPad (Swift) share the same swing rule.

## Where it stands (21 Nov)

| Area | Status |
|---|---|
| **Works** | On an iPhone XR (2018), the phone in the demo: 2 sessions, 211 clips, none lost. The iPad runs the same rule and agrees exactly with Android on the same pose. Range videos played through the app at normal speed on a mid-range Android phone (vivo V2040): 5 sessions, 2.3 hours, 422 clips, none lost. The upload queue survived a 5-minute network outage with every clip arriving intact, and uploaded 28% of the video's size. A Samsung Galaxy S21 FE ran the same 5 sessions: 422 clips, none lost. All devices are older or mid-range; see the device table in [docs/MVP_STATUS.md](docs/MVP_STATUS.md) |
| **Live camera** | Works on an iPhone XR (32.5 min, 42 clips, none lost, the same swings as feeding the video directly; `results/iphone_xr/live_johnnydtl29/NOTES.md`) and on the vivo through a GPU relay (30 min, 73 clips, none lost, upright; `results/android-gl-heat/NOTES.md`). Both filmed a screen playing a range session. Unplugged, the vivo used 22% battery and reached 44.6 °C in 30 min with no throttling (`results/android-unplugged30`); the XR used 15%. The vivo's direct camera path saved noise, so the relay is now the default |
| **Event timing** | On GolfDB's test clips, within GolfDB's tolerance: 48.6% for the shipped app, 73.6% with the optional on-device SwingNet path. Address and finish are the weak events |
| **The app** | The iPhone app shows the swing phase live, a saved-swing card with tempo and an instant replay, and a session summary. Swiping up opens every session: each swing with its 8 events, frame stepping, coach drawing tools, keep/discard/star and a sequence poster. The Android app has the same capture pipeline with simpler screens, and is the one that uploads |
| **Not measured** | How many swings it misses in a long session |

Every requirement, with its evidence and its gap: [docs/MVP_STATUS.md](docs/MVP_STATUS.md).

## Links

| What | Where |
|---|---|
| Demo video (4 min 42 s) | [Google Drive](https://drive.google.com/file/d/15U2Mb7KfhZuU3RGaxzvUKjoC49lW0uKs/view) |
| Android APK (`swing-capture.apk`, from `main`) | [Drive APK folder](https://drive.google.com/drive/folders/1BMRSa_tXUHO9nFvFoIVmZst_XCoPfOWK) or the repo's [`test-apks` release](https://github.com/anishmanchanda/golfai-swing-capture/releases/tag/test-apks) |
| Swing clips for each test video, in the `outputs/` layout | [Drive outputs folder](https://drive.google.com/drive/folders/1C1PyxjnEYN6O_e4UB41Gs77sI5_3j4Jb) |
| Everything above, plus the 44 s demo segment | [Drive golfAI folder](https://drive.google.com/drive/folders/1IFJzGtlJjBNTA_gKd8sqvATiFcfoC0-J) |
| iPhone app | Build from `ios/` with Xcode (see Build and test); there's no TestFlight build |

## Read next

| Document | What it covers |
|---|---|
| [docs/TECHNICAL_NOTE.md](docs/TECHNICAL_NOTE.md) | How it works, results, what we added, limits, tools and licences |
| [docs/MODEL_COMPARISON.md](docs/MODEL_COMPARISON.md) | The approaches considered for event timing: accuracy, phone speed, licences |
| [results/golfdb/README.md](results/golfdb/README.md) | GolfDB test-split scores, at GolfDB's tolerance and within ±100 ms |
| [outputs/README.md](outputs/README.md) | The `swings.json` manifests for each test video, and the field mapping |
| [samples/README.md](samples/README.md) | How to fetch the test videos |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | What the brief asks for, with the IDs used everywhere here |
| [docs/README.md](docs/README.md) | Index of every other doc |

## Repository layout

| Path | What it is |
|---|---|
| `shared/` | Plain Kotlin: swing rule, rolling buffer, pose scheduling, event times, result files, upload queue. Unit tests |
| `app/` | Android app, package `golfai.capture`: Camera2, MediaCodec, MediaPipe Pose Landmarker Lite |
| `ios/` | iPhone and iPad port in Swift, using Apple Vision |
| `outputs/` | Submission manifests, one folder per test video |
| `results/` | Small result files from every device run, with notes |
| `tools/` | Device runners, GolfDB scoring, packaging, viewer |
| `data/` | Videos, clips and model files. Git-ignored, never committed |

## Build and test

Needs JDK 17, the Android SDK (platform 35) and Python 3.

```bash
./gradlew --no-daemon :shared:test
```

```bash
./gradlew --no-daemon :app:assembleDebug
```

On Windows use `.\gradlew.bat` instead. The debug APK is at `app/build/outputs/apk/debug/app-debug.apk`. Built from git, it has no SwingNet: the model files are not committed (see Licences), and the app runs on the swing rule alone.

**iOS:** needs a Mac with Xcode and `xcodegen`. Run `xcodegen generate` in `ios/`, open `SwingCapture.xcodeproj`, set your signing team, and run on a device.

## Run on a phone

**From the camera:** install the APK, put the phone on a stand facing the golfer, open **Swing Capture**, drag on the preview to mark the hitting area, and press **Start**. Clips and result files are saved under `Android/data/golfai.capture/files/sessions/`.

**From a video file, as the brief asks:** `tools/run_android.py` downloads a test video, plays it through the app on a connected phone at normal speed, and pulls the results back. It works on Windows, macOS and Linux. The full procedure, including the heat and upload tests, is [docs/ANDROID_TESTS.md](docs/ANDROID_TESTS.md).

```bash
python tools/run_android.py run <label> ye40
```

For an iPhone or iPad, `tools/run_sessions.sh <device id> <label> <video>` does the same on a Mac.

**Upload server:** `tools/mock_server.py` is a local stand-in. A real server needs HTTPS.

## Make the submission outputs

```bash
python tools/package_outputs.py results/android-curveball outputs --commit 178228d
```

This wraps a device run's own `swings.json` files into GolfAI's `swing_manifest` layout at `outputs/<video_id>/swings.json`. It detects nothing again. The clips are too large for git; see [outputs/README.md](outputs/README.md).

## Review clips

On the iPhone, swipe up on the camera screen to open the sessions page: every swing with its 8 events, frame stepping, drawing tools, keep/discard/star and a sequence poster. On a laptop, open [tools/review.html](tools/review.html) in a browser (phone or laptop), pick a `swings.json` and its clips, then inspect each swing with its 8 events, accept or reject, and export the chosen clips. Or serve the repo (`python3 -m http.server`) and open `tools/review.html?manifest=<path to swings.json>&clips=<clips folder>`. Partly tested; see [docs/MVP_STATUS.md](docs/MVP_STATUS.md#curveball-json-output-pack).

## Alternatives considered

| Choice | Alternatives | Why we chose it |
|---|---|---|
| Body pose: MediaPipe Pose Lite (Android), Apple Vision (iOS) | Heavier pose models | Runs live on older phones (6–15 pose runs a second) under a licence that allows commercial use |
| Swing finding: our swing rule on hand speed and height | Running SwingNet over the whole video | The rule runs live on every pose frame and costs nothing beyond pose; SwingNet takes 8–17 s a clip and is non-commercial |
| Event timing: rule + fixed offsets (shipped), v6 SwingNet (optional, on the phone) | SwingNet unchanged; stillness for address and finish; priors refitted on GolfDB; a new sequence network | Accuracy against phone cost and licence; the numbers are in [docs/MODEL_COMPARISON.md](docs/MODEL_COMPARISON.md) |
| Clip cutting: rolling encoded buffer, cut on keyframes | Recording the whole session and cutting afterwards | Never keeps the full video and never cuts the start of a swing |

## Our improvements

- The swing rule, event offsets, rolling buffer, upload queue and both apps.
- v6: SwingNet on our rule's clips, cropped around the golfer from pose, with our fine-tuned sequence layers, events forced into order and a timing prior on address and finish. It scores 73.6% on GolfDB's test clips, against SwingNet's 70.4% on the same clips.
- SwingNet ported to the phone (LiteRT on Android, Core ML on iOS, the sequence layers and decoding in Kotlin and Swift). It matches PyTorch to within 1e-4.

Details are in [docs/TECHNICAL_NOTE.md](docs/TECHNICAL_NOTE.md#3-what-we-added-on-top-of-swingnet).

## Limitations

- No test at a real range: every live run filmed a screen indoors.
- Missed swings in a long session aren't measured.
- No shot or practice-swing detection, and no audio.
- Address and finish are the events timed least well.
- Upload is Android-only. The sessions page, instant replay and coach tools are iPhone-only.
- Clips usually start 3–4 s before address because they're cut on keyframes.
- Confidence isn't calibrated.

The full list is in [docs/TECHNICAL_NOTE.md](docs/TECHNICAL_NOTE.md#4-limits).

## Licences and tools

- **Ours:** the swing rule, event offsets, buffer, upload queue, apps, tools and the SwingNet ports to Kotlin and Swift.
- **MediaPipe Pose Landmarker Lite:** Apache 2.0. **Apple Vision:** part of iOS.
- **SwingNet and GolfDB** (McNally et al., 2019): **CC BY-NC 4.0**, non-commercial. Used as a disclosed research baseline, as GolfAI's 16 Nov reply allows. The shipped path doesn't depend on them.
- **AI tools:** most code and documents were written with Claude Code.

Full table: [docs/TECHNICAL_NOTE.md](docs/TECHNICAL_NOTE.md#5-tools-models-and-data).
