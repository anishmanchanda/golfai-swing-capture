# Camera clip test on the vivo V2040 (17 Nov 2026)

Followed [docs/archive/CAMERA_CLIP_TEST.md](../../docs/archive/CAMERA_CLIP_TEST.md) on branch `results/outputs-layout` (`ceaa7df`), by Keshav with Claude Code. Every number is **(measured)** unless marked inferred.

**Result: every camera clip is still noise in all three stream modes. Orientation now works: all three said "Filming upright" and the clips carry the 90° tag.**

## Setup

- APK: `swing-capture-camera-test.apk` as sent (65,704,217 bytes, SHA-256 starting `530913fa17d178ee`). `adb install -r -g` printed `Success` (15:07:03), with no uninstall needed.
- Phone: plugged in, 99–100%, 30.0°C before. Upright on the heat-test stand at the same lean.
- In front of the phone: a laptop playing [ASMR Golf: Driving Range Session for a High Handicap Golfer](https://youtu.be/Wmo6Q93EH0A) full screen.
- logcat cleared before the first mode. Modes run in the order `all`, `nopreview`, `smallpreview`, each with exactly the doc's `am force-stop` and `am start … --es streams MODE --es session camtest_MODE` commands.
- On the phone each time: Start, read the status line, wait 20 s, Test clip (last 3 s), wait 10 s, Stop.
- No setting or app change.

## Results

| Mode | Picture or noise? | Plays upright? | Status line after Start | `camera streams=` log line |
|---|---|---|---|---|
| all | **Noise** | Can't tell (no picture). Tagged rotation −90, so a player shows it as portrait | Filming upright (portrait) | `camera streams=all targets=3 hardware_level=3 encoder=OMX.qcom.video.encoder.avc` |
| nopreview | **Noise** | Can't tell (no picture). Tagged rotation −90 | Filming upright (portrait) | `camera streams=nopreview targets=2 hardware_level=3 encoder=OMX.qcom.video.encoder.avc` |
| smallpreview | **Noise** | Can't tell (no picture). Tagged rotation −90 | Filming upright (portrait) | `camera streams=smallpreview targets=3 hardware_level=3 encoder=OMX.qcom.video.encoder.avc` |

- The status line was read off the phone by Keshav.
- The PNGs are frames at 1 s from each `clips/test_001.mp4`, made with the doc's `ffmpeg -ss 1 … -frames:v 1` command. All three are grey and green noise, the same as in the 15 Nov heat test.
- All three test clips exist. They're 1920×1080 with H.264 High and `yuvj420p`, 3.0–3.6 s long, and ffmpeg prints no decode errors.
- **The swing clips are noise too.** The app also cut swing clips from the video on the laptop: 5 in `all`, 0 in `nopreview` and 1 in `smallpreview`. Three I checked (`all` swing_001 and swing_003, `smallpreview` swing_001) decode without errors to the same noise.
- **The orientation log line**, the same in all three modes: `sensor=90 display=90 device=0 tilt_now=0 rotation=90`. Compare the 15 Nov main session, which made an untagged clip.

## One clue for the Mac (measured, with an inferred reading)

- `ffprobe` reports **`level=10` (H.264 level 1.0)** for these camera clips: `test_001` and swing clips alike, with `has_b_frames=0`.
- A file-test clip from this phone on the same day (`data/sessions/ye40/android-swingnet-rerun/clips/swing_001.mp4`) reports `level=40` with `has_b_frames=1`.
- Level 1.0 is far too low for 1920×1080 at about 10 Mbit/s. So the codec header written into the camera clips probably doesn't describe the frames that follow (inferred). That would decode "cleanly" into noise, as seen.
- I haven't looked into it in the code, per the doc.

## Pose and SwingNet still ran on the live frames (measured)

| Mode | Frames seen | Pose runs | Swings found |
|---|---|---|---|
| all | 1761 | 380 | 5 |
| nopreview | 1251 | 239 | 0 |
| smallpreview | 1153 | 264 | 1 |

- `SwingNet: on` was logged at each start, and SwingNet ran on the noisy swing clips. Its `x_swingnet` results for these sessions are therefore not meaningful (inferred).

## Files

- `all.png`, `nopreview.png`, `smallpreview.png`: one frame from each `test_001.mp4`.
- `camtest_logcat.txt`: the `SwingCapture` lines only.
- `test_001_all.mp4` (the `all` mode test clip, 4.45 MB) stays on branch `results/android-camtest`; it was left out of main, which holds no clips.
- The three sessions in full are on the PC in `data/camtest/` and are not committed.
