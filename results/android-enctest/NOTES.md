# Camera test round 2: encoder test on the vivo V2040 (17 Nov 2026)

Followed "Round 2: encoder test" in [docs/archive/CAMERA_CLIP_TEST.md](../../docs/archive/CAMERA_CLIP_TEST.md) on `main` (`0697c8f`), by Keshav with Claude Code. Every number is **(measured)** unless marked inferred.

**Result:**
- **Every clip that was recorded is still noise**: `default`, `profile` and `720`.
- **`c2qti`** stopped because that encoder isn't on the phone.
- **`sw` recorded nothing**: the camera delivered 0 frames, and no error was logged.

## Setup

- APK: `swing-capture-encoder-test.apk` as sent (65,706,865 bytes, SHA-256 starting `f4f2ca79d4204df4`). `adb install -r -g` printed `Success` (15:46:57).
- Phone: plugged in, 100%, 29.5–32.0°C. Upright on the same stand and lean as round 1, pointing at a laptop playing [the ASMR range video](https://youtu.be/Wmo6Q93EH0A) full screen.
- `adb logcat -c` before the first mode. The modes ran in the doc's order with exactly its `am force-stop` and `am start … --es encoder MODE --es session enc_MODE` commands.
- On the phone each time: Start, 20 s, Test clip (last 3 s), 10 s, Stop. No app or setting change.

## Results

| Mode | Picture or noise? | Plays upright? | `ffprobe` level | `camera streams=` log line |
|---|---|---|---|---|
| default | **Noise** (`default.png`) | Can't tell (no picture). Tagged rotation −90, so a player shows it as portrait | 10 | `camera streams=all encoder_mode=default size=1920x1080 targets=3 hardware_level=3 encoder=OMX.qcom.video.encoder.avc` |
| profile | **Noise** (`profile.png`) | Can't tell (no picture). Tagged rotation −90 | 41 | **none logged** for this start (see below) |
| c2qti | **No clip.** The app stopped with "Encoder c2.qti.avc.encoder isn't on this phone." (on screen, and in the session's `DONE` file) | – | – | none logged |
| sw | **No clip.** The camera delivered 0 frames | – | – | **none logged** |
| 720 | **Noise** (`720.png`) | Can't tell (no picture). Tagged rotation −90 | 10 | **none logged** for this start (see below) |

**`avc encoders:` line**, logged identically at the `default`, `c2qti` and `720` starts:

```
avc encoders: OMX.qcom.video.encoder.avc (hw), c2.android.avc.encoder (sw), OMX.google.h264.encoder (sw)
```

## Details

- **The recorded test clips:**
  - `default`: 1920×1080, 3.53 s, about 9.9 Mbit/s.
  - `profile`: 1920×1080, 3.26 s, about 10.0 Mbit/s.
  - `720`: 1280×720, 3.10 s, about 10.1 Mbit/s.
  - All H.264 High, and all decode with no ffmpeg errors into grey and green noise.
  - Each session also cut 2 swing clips from the video.
  - Live pose saw real frames meanwhile:

    | Mode | Frames seen | Pose runs | Elapsed |
    |---|---|---|---|
    | default | 900 | 191 | 31 s |
    | profile | 887 | 179 | 31 s |
    | 720 | 1021 | 208 | 36 s |
- **`profile` set level 4.1, and the clip's header now says 41 instead of 10, but the picture is still noise.** So the odd level 1.0 from round 1 isn't the cause of the noise (inferred).
- **720p is noise too**, so it doesn't depend on the 1080p size (inferred).
- **Missing log lines:**
  - The app wrote its `camera streams=…` line only for `default`.
  - For `profile` and `720`, clips were recorded but no `camera streams=` line appears.
  - For `profile` and `sw`, no `avc encoders:` line appears either.
  - Every start did log the `sensor=90 … rotation=90` and `SwingNet: on` lines.
  - All `SwingCapture` lines are in `enctest_logcat.txt`.
- **`sw` in more detail** (full logcat, the app's process 23811):
  - Camera service connected at 15:55:18.942.
  - `rotation=90` at 15:55:18.992, `SwingNet: on` at 15:55:19.282, and the pose model loaded.
  - After that, nothing from the camera: `frames=0 analysed=0 pose=0` at 15:55:50 and 15:55:53, then release at Stop.
  - No error, exception or camera-configure failure line in the full logcat between Start and Stop.
  - `telemetry.csv` shows 0 frames over 33 s. `result.json` has `duration_ms` 0 and no swings, and the session ended "Stopped.".
  - Keshav says the phone's screen looked normal during it.
  - So with the software encoder, the camera session probably never started sending frames (inferred).
- **`default` logged two starts** in the same app process: 15:49:50 (orientation and SwingNet lines only) and 15:50:13 (with the encoder lines). The saved session is from the second start.
- All orientation lines read `sensor=90 display=90 device=0 tilt_now=0 rotation=90`.

## Files

- `default.png`, `profile.png`, `720.png`: one frame at 1 s from each `test_001.mp4`, made with the doc's ffmpeg command. There's no PNG for `c2qti` or `sw`, because they made no clip.
- `enctest_logcat.txt`: the `SwingCapture` lines only.
- No mp4 committed, as asked. All five sessions are on the PC in `data/enctest/`.
