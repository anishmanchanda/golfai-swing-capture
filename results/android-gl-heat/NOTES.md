# Camera test round 4: upright GPU-relay clips, then a 30-minute run in gl mode (vivo V2040, 20–21 Nov 2026)

Followed "Round 4" in [docs/archive/CAMERA_CLIP_TEST.md](../../docs/archive/CAMERA_CLIP_TEST.md), by Keshav with Claude Code. Every number is **(measured)** unless marked inferred.

**Summary:**
- **Step 1 passes:** `gl` clips are now upright portrait and not squeezed.
- **Step 2 ran 30 minutes, but PLUGGED IN, not unplugged.** The phone's charging log shows it on USB the whole time. **So this is not the unplugged M6 heat test.** Keshav chose to commit it labelled as plugged in.

## Setup

- `main` at `314dd7d`.
- APK: `swing-capture-gl2-test.apk` from the `test-apks` release (`gh release download test-apks -p swing-capture-gl2-test.apk -R anishmanchanda/golfai-swing-capture`). It's 65,512,536 bytes, SHA-256 starting `c73719396e5c930f`. `adb install -r -g` printed `Success` (23:24:33).
- Phone upright on the same stand and lean as rounds 1–3, pointing at a laptop playing [the ASMR range video](https://youtu.be/Wmo6Q93EH0A) full screen.
- `adb logcat -c` before step 1. The doc's commands were used. No app or setting change.

## Step 1: orientation check (`gl`, session `gl2_check`, plugged in)

- **Upright: yes.**
  - `gl2.png` (plain ffmpeg command, rotation tag applied) is **1080 wide × 1920 high**, so portrait.
  - The laptop's top edge is at the top and the keyboard at the bottom, the horizon is level, and the golfer stands upright.
  - Keshav opened the clip in Windows Media Player and it **plays upright**.
- **Squeezed: no.** The golf balls in the tray are round, and the laptop screen, tray and trees look normal (judged by eye from `gl2.png`).
- **The clip:** `test_001.mp4`, stored 1920×1080 with rotation tag −90, 3.73 s, H.264 level 10, 0 ffmpeg decode errors.
- **Log** (`gl2_check_logcat.txt`, copied from the screen output at the time):
  - `rotation=90`, `SwingNet: on` and the `avc encoders:` line.
  - `gl relay frames=1157`.
  - No `gl relay ready`, no `gl relay first frame` and no `camera streams=` line was logged for this run.
- Only part of the golfer is in view at the top left. That's down to the video's framing and how close the phone was, not the app (inferred).

## Step 2: 30-minute run in `gl` mode, session `gl_heat30`: PLUGGED IN

**What happened (measured):**
- Before the run, the phone charged on USB to 83% (30.0°C at 23:41).
- The app was launched at 23:41:57. Keshav pressed Start at about 23:44 (PC clock) and Stop at about 00:14, then plugged in. The pull ran at 00:14:26.
- **The phone was not unplugged during the run.** `dumpsys batterystats --history` (`gl_heat30_plug_history.txt`) shows:
  - At about 23:34 (+3d06h59m47s): unplugged for about 13 s, then on an **AC charger** (`plug=ac`).
  - At about 23:41 (+3d07h06m24s): unplugged for **11 s**, then back on **USB** (`plug=usb`, 83%).
  - **After that, no unplug at all** up to the pull at 00:14.
  - The clock times are worked out from the log's relative timestamps, anchored on its "dump" entry at the time of the pull (inferred to within about a minute).
- The battery staying at 84% from start to end fits charging (measured).

| Quantity | Value | |
|---|---|---|
| Minutes run | 30.1 (`elapsed_s` 1808; `result.json` `duration_ms` 1,807,803) | measured |
| Battery % start → end | 84% → 84% (charging) | measured |
| Battery temperature start → peak | 30.8°C → **45.2°C**, still rising at the end: 34.1 at 3 min, 37.1 at 6, 39.3 at 9, 40.8 at 12, 42.1 at 15, 43.0 at 18, 44.0 at 21, 44.6 at 24, 45.1 at 27, 45.2 at 30 | measured, `telemetry.csv` |
| Battery temperature right after Stop (`dumpsys battery`, 00:14) | 45.2°C | measured |
| Highest `thermal_status` | none | measured |
| Pose fps (last `pose_runs` / `elapsed_s`) | 10310 / 1808 = 5.70 | measured |
| Camera frames seen | 51658 (28.6 fps); `gl relay frames=51666` | measured |
| Frames dropped | 35732 | measured |
| Clips | 73 (74 files pulled; the last telemetry row says 73, `result.json` has 73 swings) | measured |
| Clips lost | 0 | measured |

- **Not an M6 result:** charging adds heat, so this peak is probably higher than an unplugged run would reach (inferred). The 15 Nov unplugged camera run (`results/android-m6`) peaked at 43.0°C with the direct encoder path.
- **The two swing clips play upright:**
  - `gl_heat30_swing_010.png` and `gl_heat30_swing_040.png` are frames at 1 s from `swing_010.mp4` (2.93 s) and `swing_040.mp4` (4.06 s), made with the plain ffmpeg command, tag applied.
  - Both are real pictures, upright and not squeezed: the golfer at full height on the laptop screen, at the top of the swing and at address.
  - Both clips decode with 0 errors and carry the −90 tag.
- **View labels in `result.json`:** 26 down_the_line right-handed, 10 face_on right-handed, 1 face_on left-handed, and 36 with no label or only one of the two labels (measured).
- **Log:** `gl_heat30_logcat.txt` holds only the last 11 minutes of SwingCapture lines (from 00:03:18), because the phone's log buffer filled during the 30 minutes. So the start lines (`rotation=`, `gl relay ready`, `camera streams=`) aren't in it. Its last line is `gl relay frames=51666` at 00:14:06.

## Files

- `gl2.png`: step 1 frame, tag applied.
- `gl2_check_logcat.txt`, `gl_heat30_logcat.txt`: SwingCapture lines only.
- `gl_heat30/telemetry.csv`, `gl_heat30/result.json`.
- `gl_heat30_swing_010.png`, `gl_heat30_swing_040.png`: one frame from each of two swing clips, tag applied.
- `gl_heat30_plug_history.txt`: the plug and charging lines from `dumpsys batterystats --history`, which show the phone stayed plugged in.
- No mp4 committed. The full sessions are on the PC in `data/gltest/gl2_check` and `data/gltest/gl_heat30`.

## Still open

- **The unplugged 30-minute heat test (M6) in `gl` mode.** It needs a cool start, and the cable pulled before Start.
