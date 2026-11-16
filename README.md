# GolfAI Lane 1A: Swing Capture

Records a range session on a phone and keeps only the swings. **MVP: works end to end on an Android emulator and has processed about 3 hours of video on an iPad. Swing accuracy against human review isn't measured yet, and the 30-minute heat test on a mid-range phone is still to do.** See [MVP status](docs/MVP_STATUS.md) for exactly what's proven.

**Testing on an Android phone from Windows?** Start with [the Android tests](docs/ANDROID_TESTS.md) and [the prompt for Claude Code](docs/FRIEND_PROMPT.md).

- [MVP status](docs/MVP_STATUS.md)
- [What GolfAI expects](docs/REQUIREMENTS.md)
- [Design decisions](docs/DESIGN.md)
- [Test plan](docs/TEST_PLAN.md)
- [Plan, risks and open decisions](docs/PLAN.md)

## Submission layout

| Path | What it is |
|---|---|
| [`outputs/<video_id>/swings.json`](outputs/README.md) | One manifest per test video in GolfAI's `swing_manifest` format: every swing with all 8 events. The field mapping and what is missing are in `outputs/README.md` |
| [`samples/`](samples/README.md) | How to fetch the test videos |
| [`docs/MODEL_COMPARISON.md`](docs/MODEL_COMPARISON.md) | The approaches considered for event timing: accuracy, phone speed, licences |
| [`results/golfdb/README.md`](results/golfdb/README.md) | GolfDB test-split scores, at its own tolerance and within ±100 ms |

## Layout

| Path | What it does |
|---|---|
| `shared/` | Plain Kotlin: swing rule, view and handedness, rolling buffer, pose scheduling, upload queue, result file, replay tool |
| `app/` | Android app: camera, video-file test mode, pose (MediaPipe), clip writer |
| `ios/` | iPhone and iPad port in Swift, using Apple Vision |
| `tools/run_android.py` | Runs test videos through the Android app, on Windows too |
| `tools/run_sessions.sh` | Runs test videos through the iPhone or iPad app. Mac only |
| `tools/make_review.py` | Makes clips-only and leftovers videos for checking a run by eye. Mac only |
| `tools/compare_results.py` | Compares two result files by impact time |
| `results/` | Small result files from each device |
| `tools/extract_pose.py` | Caches pose from a video on the laptop |
| `tools/evaluate.py` | Scores results against hand labels |
| `tools/mock_server.py` | Local stand-in for the upload server |
| `tools/viewer.html` | Plays a video with its results on top. Open it in Chrome |
| `labels/TEMPLATE.json` | Label format; the rules are in the test plan |

## Setup

Needs JDK 17, the Android SDK (platform 35) and Python 3. On this Mac:

```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@17
```

```bash
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
```

For pose extraction and downloading videos:

```bash
python3 -m venv .venv && .venv/bin/pip install mediapipe yt-dlp
```

```bash
mkdir -p data/models && curl -fsSL -o data/models/pose_landmarker_lite.task https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/latest/pose_landmarker_lite.task
```

## Run the tests

```bash
./gradlew --no-daemon :shared:test
```

```bash
python3 tools/test_evaluate.py && python3 tools/test_extract_pose.py && python3 tools/test_mock_server.py
```

These prove the logic only. Real results come from the runs below.

## Run on a phone

Turn on USB debugging, connect the phone, then build and install:

```bash
./gradlew --no-daemon :app:assembleDebug
```

```bash
~/Library/Android/sdk/platform-tools/adb install -r -g app/build/outputs/apk/debug/app-debug.apk
```

Hold the phone sideways on a stand and open **Swing Capture**. You can drag on the preview to mark the hitting area, then press **Start**.

Three checks to do first:

1. **Buffer:** press **Start**, wait 10 seconds, wave at the camera, then press **Test clip** about a second later. `clips/test_001.mp4` must show the wave, and must play the right way up.
2. **Heat baseline:** leave it running for 30 minutes on a stand. `telemetry.csv` logs battery, temperature and thermal status every 30 seconds.
3. **Swings:** film real swings, press **Stop**, and check `clips/` and `result.json`.

Copy everything back:

```bash
~/Library/Android/sdk/platform-tools/adb pull /sdcard/Android/data/golfai.capture/files/sessions data/phone/
```

## The brief's file test

Plays a video through the app at normal speed, as if it came from the camera. Convert it to H.264 first, because clips can't be cut from VP9:

```bash
ffmpeg -i data/sessions/ref10/video.mp4 -an -c:v libx264 -preset veryfast -crf 23 -g 30 -bf 0 data/sessions/ref10/video_h264.mp4
```

```bash
~/Library/Android/sdk/platform-tools/adb push data/sessions/ref10/video_h264.mp4 /sdcard/Android/data/golfai.capture/files/session.mp4
```

Start the mock upload server. On the emulator, the Mac is at `10.0.2.2`. A real phone needs your Mac's address, and the server would need to listen on it:

```bash
python3 tools/mock_server.py --port 8000 --out data/uploads
```

Then start the test. `roi` is the hitting area as x,y,w,h fractions, and is optional:

```bash
~/Library/Android/sdk/platform-tools/adb shell am start -n golfai.capture/.MainActivity --es video /sdcard/Android/data/golfai.capture/files/session.mp4 --es session test1 --es server http://10.0.2.2:8000/v1/upload
```

The session is finished when `sessions/test1/DONE` appears. Besides clips and `result.json`, the file test also saves `landmarks.csv`, for comparing with the laptop.

## Re-test loop on the laptop

Runs the same swing rule that ships, over cached pose, in seconds:

```bash
.venv/bin/python -I tools/extract_pose.py data/sessions/ref10/video.mp4 --model data/models/pose_landmarker_lite.task --out data/sessions/ref10/landmarks.csv
```

```bash
./gradlew --no-daemon :shared:run --args="$PWD/data/sessions/ref10/landmarks.csv $PWD/data/sessions/ref10/result.json"
```

```bash
python3 tools/evaluate.py labels/ref10.json data/sessions/ref10/result.json
```

Add `--roi 0,0.2,0.62,0.8` to the first command when other people in frame are larger than the golfer.

## Tools and models used

Built with Claude Code. Kotlin, Android Camera2 and MediaCodec, MediaPipe Pose Landmarker Lite, OpenCV (laptop only). Test videos are from the links in the brief and aren't included.
