# Camera test round 3: GPU relay on the vivo V2040 (20 Nov 2026)

Followed "Round 3: GPU relay" in [docs/archive/CAMERA_CLIP_TEST.md](../../docs/archive/CAMERA_CLIP_TEST.md) on `main` (`e667bd2`), by Keshav with Claude Code. Every number is **(measured)** unless marked inferred.

**Result:**
- **The GPU relay (`gl`) records real pictures. `default` is still noise.**
- **But `gl` clips play sideways.** The stored frames are already upright, and the clips still carry the 90° rotation tag.

## Setup

- APK: `swing-capture-gl-test.apk` (65,718,129 bytes, SHA-256 starting `53ae93d98575a472`). It came from the file sent over WhatsApp, not from the Drive folder. `adb install -r -g` printed `Success` (22:39:07), with the same signing key.
- Phone: plugged in, 75% and 26.8°C at install. Upright on the same stand and lean as rounds 1–2, pointing at a laptop playing [the ASMR range video](https://youtu.be/Wmo6Q93EH0A) full screen.
- `adb logcat -c`, then `default` and `gl` with the doc's `am force-stop` / `am start … --es encoder MODE --es session gl_MODE` commands.
  - On the phone each time: Start, 20 s, Test clip (last 3 s), 10 s, Stop.
  - The first `default` launch (22:39) was relaunched at 23:00 at Keshav's request, before anything was recorded. Only the 23:00 run exists.
- No app or setting change.

## Results

| Mode | Picture or noise? | Plays upright? | `gl relay frames=` | Swings found (gl_long) |
|---|---|---|---|---|
| default | **Noise** (`default.png`) | Can't tell (no picture). Tagged rotation −90 | – | – |
| gl | **Real picture** (`gl.png`): laptop, golfer, range mat | **No, it plays sideways** (see below) | 1139 | 13 (in `gl_long`, 346 s) |

- **Test clips:**
  - `default` `test_001.mp4`: 1920×1080, H.264 High, level 10, 3.90 s, tagged −90.
  - `gl` `test_001.mp4`: the same format, 3.69 s, tagged −90.
  - Both decode with 0 ffmpeg errors.
- **Sideways:**
  - With the tag applied, as players do and as in `gl.png`, the scene is turned 90° and the golfer lies on their side.
  - With the tag ignored (`gl_stored_frame_untagged.png`, made with `-display_rotation 0`), the stored frame is already upright.
  - So the relay's frames come out upright and the 90° hint turns them again (inferred: the rotation is applied twice).
  - I haven't checked whether the upright stored frame is also squeezed from portrait into landscape (unverified).
- **Log lines:**
  - `gl` run: `avc encoders: …` (23:02:39), `gl relay first frame` (23:02:40), `gl relay frames=1139` (23:03:19).
  - **No `gl relay ready` line and no `camera streams=` line was logged for that run.**
  - The `gl_long` run logged both: `gl relay ready 1920x1080 EGL 1.0` and `camera streams=all encoder_mode=gl size=1920x1080 targets=3 hardware_level=3 encoder=OMX.qcom.video.encoder.avc`.
- **Orientation:** every start logged `sensor=90 display=90 device=0 tilt_now=0 rotation=90`.

## gl_long (3-minute `gl` run with the golf video playing)

Keshav pressed Stop after 345 s, longer than the 3 minutes asked for. The session ended "Stopped." (measured).

| | |
|---|---|
| Length | 345.8 s (`result.json` `duration_ms` 345825; last telemetry row `elapsed_s` 346) |
| Camera frames (last telemetry row) | 9895, at 28.6 fps |
| `gl relay frames=` | 9903 |
| Pose fps (last `pose_runs` / `elapsed_s`) | 2174 / 346 = 6.28 |
| Frames analysed / dropped | 3749 / 6146 |
| Swings found (clips) | 13, 0 lost |
| Battery / temperature, last row | 79%, 37.4°C (plugged in), `thermal_status` none |

**Do its swing clips play?**
- Yes, with the same sideways caveat.
- `swing_001.mp4` (4.40 s) and `swing_002.mp4` (4.83 s) decode with 0 ffmpeg errors and are tagged −90.
- Nine frames from each, read upright with the tag ignored (`gl_long_swing001_002_frames.png`), show a real picture of the on-screen golfer going from address through the swing.
- Both clips start with the golfer still at address, before the swing (judged by eye from those frames; inferred).

## Files

- `default.png`, `gl.png`: one frame at 1 s from each `test_001.mp4`, with the doc's ffmpeg command, so the tag is applied.
- `gl_stored_frame_untagged.png`: the same `gl` frame read with the rotation tag ignored.
- `gl_long_swing001_002_frames.png`: 9 frames each from `gl_long` swing clips 1 and 2, tag ignored.
- `logcat.txt`: every line containing `SwingCapture` (`adb logcat -d | grep SwingCapture`).
- `gl_long/telemetry.csv`, `gl_long/result.json`.
- No mp4 committed. All three sessions are on the PC in `data/gltest/`.
