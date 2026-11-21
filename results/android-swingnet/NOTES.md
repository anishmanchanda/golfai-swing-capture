# Android results: android-swingnet (vivo V2040, SwingNet on the phone, ye40)

**Update, rerun the same day (`ye40-rerun/`): this one finished.** See "Rerun" below. The rerun is the complete one: all 172 clips have `x_swingnet`, and the app wrote its own `DONE`. The first run, described from "Phone, app and setup" on, stopped early because of the runner's stall rule.

One experimental run on 17 Nov 2026 (12:51–13:37 IST) by Keshav with Claude Code, following [docs/archive/SWINGNET_PHONE_TEST.md](../../docs/archive/SWINGNET_PHONE_TEST.md). Every number is marked **(measured)** or **(inferred)**.

**Summary:**
- The ye40 video ran to the end, and SwingNet was on.
- **The runner marked the session INCOMPLETE (stopped)** during the SwingNet wait after the video and force-stopped the app. By then SwingNet had done 162 of 170 clips, and **`swings.json` holds `x_swingnet` for 139**.
- No crash. Pose rate didn't drop compared with the earlier ye40 run.

## Phone, app and setup

- Phone: vivo V2040, Qualcomm SM7150, Android 13, arm64, 7.8 GB RAM (`phone.json`) (measured).
- App: the **`swing-capture-debug.apk` that was sent** (65,702,601 bytes, SHA-256 starting `29e5910776c972ff`), installed with `adb install -r -g`. It wasn't built here; the SwingNet model files aren't in git. Repo branch: `results/swingnet-phone` at `12b9327`. `tools/run_android.py` is unchanged from `main`.
- **Install step:**
  - The first `adb install -r -g` failed with `INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package golfai.capture signatures do not match newer version; ignoring!`. The installed app was a local debug build with a different key (measured).
  - Before uninstalling, the app's whole phone folder was backed up to the PC: 565 files, 1,039,594,230 bytes, every file size checked against the phone (measured).
  - The two old upload queues in that folder (`outbox_before_m6`, 441 files; `outbox_camera_m6`, 12 files) were byte-identical to session copies already on the PC (measured).
  - Then `adb uninstall golfai.capture` and the APK installed (measured).
- **Plugged in over USB, phone upright.** The doc says unplugged, but the runner needs the USB connection to start, watch and pull the run, so Keshav chose plugged in. The phone was charging throughout: battery 96% to 98% (measured).
- "Stay awake while charging" was already on from earlier runs and wasn't changed (measured).
- The ye40 video file is byte-identical in size to the Mac's copy, the same file as `results/android-curveball/ye40` (measured).
- logcat was cleared just before the run, so the log has only this run.

## Was SwingNet on

Yes. `adb logcat -d -s SwingCapture` printed (measured):

```
11-17 12:51:26.670  9322  9322 I SwingCapture: SwingNet: on
```

The app logged `video 1080x1920 rotation=0 analysis=540x960`. The full SwingCapture log is in `ye40/logcat_SwingCapture.txt`.

## Did the run finish

- **The video part finished:** `telemetry.csv` runs to `elapsed_s` 2410, the video's full length, with 170 clips and 0 lost (measured).
- **The SwingNet wait did not finish.** The runner printed (measured):

```
13:37:12 ye40: pulling (stopped)
13:37:21 ye40: INCOMPLETE (stopped). Saved what it had; running again retries it
```

- **Why it stopped:** `telemetry.csv` stops growing when the video ends (about 13:31:46). The runner treats 300 s without growth as a stopped session, and at its next 30 s check (13:37:12) it gave up. The app was still working at that point: it logged SwingNet on `swing_162` at 13:37:02 (measured). So this was the runner's stall rule, not a crash (inferred from the timing).
- **What the runner then did** (its normal INCOMPLETE path; measured from the code and outcome):
  1. Ran `am force-stop golfai.capture`.
  2. Pulled the session.
  3. Deleted the session and the video on the phone.
  4. So nothing more could be pulled afterwards.
- **SwingNet progress:**
  - At the end of the video: 140 of 170 clips done (measured, logcat).
  - When the app was stopped: 162 done, **8 never done** (`swing_163` to `swing_170`) (measured).
  - At about 16 s a clip, those 8 needed about 2 more minutes, inside the app's 15-minute limit (inferred).
- **`swings.json` as pulled has `x_swingnet` on 139 swings** (`swing_001` to `swing_139`), not 162 (measured). The file was probably last written when the video ended, with later SwingNet results kept in memory and lost at the force-stop (inferred; not checked in the code).
- No `x_swingnet` block has an error (measured).

## Crashes

None. The SwingCapture log has no error or exception lines, and the full logcat has no `FATAL`, `ANR` or low-memory kill for the app (measured). The app ended because the runner force-stopped it.

## Temperature and speed (plugged in, so not an M6 result)

| | This run (SwingNet on) | Earlier ye40, `android-curveball` (15 Nov) | |
|---|---|---|---|
| Battery temperature at start | 28.8°C | – | measured |
| Battery temperature at the end of the video (last telemetry row) | 35.8°C | 34.0°C | measured |
| Peak battery temperature | 35.8°C (app and runner readings) | 36.4°C | measured |
| Runner's reading when the app was stopped (13:37:11) | 34.9°C | – | measured |
| Highest `thermal_status` | none | none | measured |
| Pose runs per second (last `pose_runs` / `elapsed_s`) | 16349 / 2410 = 6.78 | 15395 / 2410 = 6.39 | measured |
| Frames analysed | 49003 | 37030 | measured |
| Clips | 170 | 175 | measured |
| Clips lost | 0 | 0 | measured |

- **No drop in pose rate with SwingNet on:** 6.78 against 6.39 (measured). One run each, so how much of that difference is run-to-run variation is unknown.
- Not hotter than the earlier ye40 run by these readings (measured). No one judged by hand whether it felt hotter.

**Swings against other runs** (`compare_results.py` matching, impacts within 500 ms; measured):
- Against the earlier phone ye40 (`android-curveball`, 175 clips): 164 in common, 11 only in the earlier run, 6 only now.
- Against `ipad_v5` (169): 159 in common, 10 iPad-only, 11 phone-only.
- Against `ipad_v4`: 153 in common, 4 iPad-only, 17 phone-only.

## SwingNet cost per clip (139 clips in `swings.json`, measured)

| | Median | Min | Max | Total |
|---|---|---|---|---|
| Frames per clip | 190 | 100 | 311 | 27,197 |
| Decode (ms) | 3,547 | 1,935 | 5,804 | 502,967 |
| Image layers, `cnn_ms` | 3,021 | 1,545 | 5,041 | 431,164 |
| Sequence layers, `seq_ms` | 9,942 | 4,862 | 16,442 | 1,409,050 |
| Total per clip (ms) | 16,384 | – | 27,226 | 2,343 s |

- The video makes a clip about every 14 s on average (2410 s / 170 clips, measured). SwingNet takes about 16 s per clip (median, measured).
- So the backlog grew during the video: 30 clips were waiting at the end (measured), and with longer sessions it would keep growing (inferred).

## Rerun (`ye40-rerun/`), 13:44–14:35 IST

**Setup:**
- Same phone, the same installed APK and the same ye40 file. Plugged in and upright, started at 31.9°C and 98% (measured).
- Started straight after the first run, so not a cold start. logcat was cleared first.
- **What was different: only how the run was watched.** `ye40-rerun/rerun_swingnet.py` (saved here) uses `tools/run_android.py`'s own helpers to do the same push and the same `am start -S … --es video … --es session ye40`.
  - Instead of giving up after 300 s without telemetry growth, it waits for the app's own `DONE` file, for up to 20 minutes after telemetry stops. The app's backlog limit is 15 minutes.
  - It keeps the runner's heat stop (45°C or critical).
  - The runner, the app and the settings were not changed.
- `SwingNet: on` was logged at 13:44:53.274 (measured).

**Outcome (measured):**
- The video ended at 2410 s.
- The watcher saw telemetry stop at 14:30:38.
- **The app wrote `DONE` ("File test finished.") and the watcher picked it up at 14:34:42.**
- At the end of the video SwingNet had done 136 clips. The remaining 36 were done by 14:34:40, about 9 minutes after the video ended.
- **All 172 clips have `x_swingnet`; 0 errors.**
- No crash: the SwingCapture log has no errors, and the full logcat has no `FATAL`, `ANR` or low-memory kill. The log is in `ye40-rerun/logcat_SwingCapture.txt`.
- After pulling I force-stopped the app, as the runner does after a finished video. The session was left on the phone.

| | Rerun | First run | Earlier ye40 (`android-curveball`) | |
|---|---|---|---|---|
| Battery temperature at the end of the video | 36.2°C | 35.8°C | 34.0°C | measured |
| Peak battery temperature | 36.2°C | 35.8°C | 36.4°C | measured |
| Runner's reading at `DONE` (14:34:42) | 35.2°C | – | – | measured |
| Highest `thermal_status` | none | none | none | measured |
| Pose runs per second | 16102 / 2410 = 6.68 | 6.78 | 6.39 | measured |
| Clips (lost) | 172 (0) | 170 (0) | 175 (0) | measured |
| Clips with `x_swingnet` | 172 | 139 | – | measured |

**Swings against other runs** (`compare_results.py`, measured):
- Against `ipad_v5` (169): 162 in common, 7 iPad-only, 10 phone-only.
- Against `ipad_v4` (157): 155 in common.
- Against the first run (170): 165 in common.
- Against `android-curveball` (175): 166 in common.

The rerun started warmer (31.9°C against 28.8°C) because it followed the first run straight away (measured). Pose rate is again no lower than the run without SwingNet (6.68 against 6.39).

**SwingNet cost per clip, all 172 clips (measured):**

| | Median | Min | Max | Total |
|---|---|---|---|---|
| Frames per clip | 189 | 98 | 310 | 33,029 |
| Decode (ms) | 3,630 | 1,866 | 5,699 | 625,717 |
| `cnn_ms` | 3,103 | 1,451 | 5,007 | 533,699 |
| `seq_ms` | 10,208 | 4,648 | 16,405 | 1,779,012 |
| Total per clip (ms) | 16,971 | – | 27,111 | 2,938 s |

Clips arrive about every 14 s (2410 s / 172) and SwingNet takes about 17 s each (median), so a backlog builds during the video. Here it was 36 clips at the end, cleared in about 9 minutes (measured). A longer session would build a longer backlog (inferred).

## Files

- `ye40-rerun/`: `result.json`, `swings.json` (with `x_swingnet` on all 172), `telemetry.csv`, `system_temps.csv`, `landmarks.csv`, `logcat_SwingCapture.txt` and `rerun_swingnet.py`. Its clips are on the PC in `data/sessions/ye40/android-swingnet-rerun/clips/` (172 files), not committed.
- `ye40/`: `result.json`, `swings.json` (with `x_swingnet`), `telemetry.csv`, `system_temps.csv`, `landmarks.csv` and `logcat_SwingCapture.txt`. Plus `phone.json`.
- **Clips are not committed and not uploaded to Drive for this run**, as asked. They're on the PC in `data/sessions/ye40/android-swingnet/clips/` (170 files).
