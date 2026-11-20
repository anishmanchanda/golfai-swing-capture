# Unplugged live-camera heat test (M6), vivo V2040, 21 Nov 2026

By Keshav with Claude Code. Every number is **(measured)** unless marked inferred.

**Summary:**
- **The phone was on battery from Start to Stop** (from the charging log, below).
- **The run lasted 72.1 minutes, not 30.** Keshav forgot to press Stop at 30 minutes. The 30-minute figures are given alongside the full-run figures.
- **Battery temperature at 30 min was 44.6°C.** After that it levelled off, reaching a peak of 45.6°C at 71 min. `thermal_status` stayed `none` the whole time.
- **0 clips lost.** The clips play upright.
- **No new clips after 29.6 min.** The likely cause is the laptop video ending (inferred, see below).

## Setup

- `main` at `240bd3c` (the GPU relay is the default).
- APK: `swing-capture.apk` from the `test-apks` release, 65,632,869 bytes, SHA-256 starting `6e0fd37156cb763b`. `adb install -r -g` printed `Success` (01:00:30).
- Before launch, the phone read 84% and 27.6°C, on USB (`battery_before.txt`).
  - It had charged to at least 80% and cooled, as asked. I didn't time the cooling.
  - The first telemetry row agrees: 84%, 27.6°C.
- Then `adb logcat -c`, and the launch at 01:00:38 with `am start -n golfai.capture/.MainActivity --es session vivo_unplugged30`.
- The phone stood upright on the same stand, pointing at the laptop, which played a golf range video full screen.
- No app or setting change.

## Was it unplugged the whole time? Yes

`plug_history.txt` holds the plug lines from `dumpsys batterystats --history`. I converted its relative times to clock times using its `TIME: 2026-11-21-02-01-52` entry at +3d09h26m55s (to within a second).

| Log entry | Clock time | Event |
|---|---|---|
| +3d08h25m19s `plug=usb +plugged` | 01:00:16 | Plugged in for the install |
| +3d08h25m57s `plug=none -plugged` | **01:00:54** | Cable pulled |
| (telemetry) | about 01:01:12 | Start pressed (Stop time minus 4325 s) |
| (logcat) | 02:13:17 | Last frame line, so Stop |
| +3d09h38m35s `plug=usb +plugged` | **02:13:32** | Plugged back in, at 28% and 45.6°C |

- No other plug event lies between 01:00:54 and 02:13:32.
- The battery fell from 84% to 29%, which fits being on battery the whole time.

## Results

| Quantity | First 30 min (row at `elapsed_s` 1806) | Whole run | |
|---|---|---|---|
| Minutes run | 30 | **72.1** (`elapsed_s` 4325; `result.json` `duration_ms` 4,324,266) | measured |
| Battery % | 84 → 62 | 84 → **29** (55% used; `battery_used_pct` 55) | measured |
| Battery temperature | 27.6°C → 44.6°C | 27.6°C → peak **45.6°C** (at 4260 s, still 45.6 at the end) | measured, `telemetry.csv` |
| Highest `thermal_status` | none | **none** (every row) | measured |
| Pose fps (`pose_runs` / `elapsed_s`) | 10479 / 1806 = 5.80 | **23584 / 4325 = 5.45** | measured |
| Camera frames seen | – | 123779 (28.6 fps); `gl relay frames=123788` | measured |
| Frames dropped | – | **75825** | measured |
| Clips | 70 | **70** (70 files in `clips/`, 70 swings in `result.json`) | measured |
| Clips lost | 0 | **0** | measured |

**Temperature curve (°C), every 6 minutes:** 27.6 at 0 min, 35.4 at 6, 39.5 at 12, 42.2 at 18, 43.8 at 24, 44.6 at 30, 44.6 at 36, 44.5 at 42, 44.5 at 48, 44.7 at 54, 45.0 at 60, 45.3 at 66, 45.6 at 72 (measured).
- It rose for the first 30 minutes, then held between about 44.5 and 45.6.
- The runner's heat-stop line of 45°C was crossed after about 60 min. This test doesn't use the runner, so nothing stopped it.

**Comparison with earlier runs:**
- The plugged-in `gl` run (`results/android-gl-heat`) reached 45.1°C at 27 min and 45.2°C at 30.
- This unplugged run reached 44.6°C at 30 min.
- So the two are close at 30 minutes (measured). One run each.

**No clips after 29.6 min:**
- The last new clip appears in telemetry at 1776 s. After that the count stays at 70 to the end, while the camera, the relay and pose keep running.
- The likely cause is the laptop video ending or pausing (inferred). No one watched the laptop then, so this is unverified.
- So the last 42 minutes test heat and battery drain, not swing finding.

**Do the clips play upright? Yes:**
- I made `swing_010.png` and `swing_040.png` with the plain ffmpeg command (`ffmpeg -ss 1 -i <clip> -frames:v 1`), so the rotation tag is applied.
- Each PNG is 1080 wide × 1920 high. Both show real, upright, unsqueezed pictures of the golfer at address on the laptop screen, with the keyboard at the bottom (judged by eye).
- `swing_010.mp4` (4.40 s) and `swing_040.mp4` (4.90 s) are stored at 1920×1080 with a −90 tag, and both decode with 0 ffmpeg errors.
- I didn't open them in a player here.

**Other notes:**
- `pending_uploads` went from 301 to 373. That's this session's clips added to the queue left over from earlier runs. Nothing was uploaded, and `uploaded_mb` is 0 (measured).
- **The log is incomplete.** `logcat_SwingCapture.txt` has only 24 lines, from 02:02:30 to 02:13:17, because the phone's log buffer filled during the run. So the start lines (`rotation=`, `gl relay ready`) aren't in it. Its last line is `gl relay frames=123788`. I didn't enlarge the buffer, because that would be a setting change.
- The session's `DONE` file says `Stopped.`

## Files

- `battery_before.txt`, `battery_after.txt` (02:13:40, after plug-in): `dumpsys battery`.
- `plug_history.txt`: the plug lines from `dumpsys batterystats --history`.
- `logcat_SwingCapture.txt`: the SwingCapture lines from `adb logcat -d -s SwingCapture`.
- `vivo_unplugged30/telemetry.csv`, `vivo_unplugged30/result.json`.
- `swing_010.png`, `swing_040.png`.
- No mp4 committed. The full session (70 clips) is on the PC in `data/gltest/vivo_unplugged30`.
