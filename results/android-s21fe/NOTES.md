# Android results: android-s21fe (Samsung Galaxy S21 FE)

Video runs on 20–21 Nov 2026, 23:34–01:54 IST, by Claude Code with `tools/run_android.py`, following "Test 2: Video runs" in `docs/ANDROID_TESTS.md`. The phone was **plugged in over USB and charging** the whole time, with Stay awake on, left alone, and the videos played at normal speed. Everything here is **measured** unless it says otherwise.

## Phone and code

- Phone: Samsung Galaxy S21 FE, **SM-G990B2**, Qualcomm SM8350 (Snapdragon 888), **Android 16** (build `BP2A.250605.031.A3.G990B2XXSKIZH2`, security patch 2026-08-05), arm64-v8a, 7.5 GB RAM (`phone.json`).
- Build: `main` at **`6d90689`**, nothing changed locally. `:shared:test` passed; debug APK built and installed. `main` has moved on since (`240bd3c` makes the GPU relay the camera's default path). That change touches only the live camera, not the video-file path or pose, so it doesn't affect these runs (inferred from the diff: 2 lines in `CameraSource.kt`, 4 in `MainActivity.kt`).
- Videos: fetched with `run_android.py fetch` (yt-dlp 2026.10.26), each byte-identical in size to the sizes in `run_android.py`.

## Results

Pose fps = last `pose_runs` / `elapsed_s`. Peak temperature is the higher of the app's (`telemetry.csv`) and the runner's (`system_temps.csv`) battery readings. Clips are swing clips saved.

| Video | Minutes | Clips | Lost clips | Pose fps | Battery temp start → peak (°C) | Highest thermal_status | Frames dropped / seen |
|---|---|---|---|---|---|---|---|
| lefty16 | 16.6 | 39 | 0 | 7.89 | 32.4 → 32.5 | none | 5,714 / 29,984 (19%) |
| johnnydtl29 | 29.1 | 43 | 0 | 8.38 | 32.0 → 32.7 | none | 20,598 / 104,712 (20%) |
| johnnyfo29 | 29.4 | 87 | 0 | 7.61 | 32.0 → 32.0 | none | 10,620 / 52,775 (20%) |
| ye40 | 40.2 | 180 | 0 | 8.13 | 32.0 → 32.0 | none | 15,663 / 72,295 (22%) |
| adam22 | 22.1 | 73 | 0 | 14.33 | 30.8 → 32.9 | none | 24,802 / 79,675 (31%) |
| **Total** | **137.4** | **422** | **0** | | | | |

- All 5 finished (`DONE`), none `INCOMPLETE`, and the heat cut-off never fired. `thermal_status` stayed `none` (0) in every app and runner reading.
- Pose fps is 7.6–8.4 on four videos, above the doc's 5 fps bar and below 10, where it says detection may suffer. adam22 runs higher (14.3); it's the backlit 60 fps video, where the scheduler asks for full-rate pose more often (inferred).
- About 20% of frames are counted as dropped on every video (31% on adam22). Frames still arrived at the video's rate (30.0 or 60.0 a second), so these are frames the analysis side skipped, not lost video (inferred from the columns). Lost clips are 0 everywhere.
- Battery numbers mean nothing here: the phone was charging (99–100%).

## Compared with the iPad (`ipad_v5`) and the vivo (`android-curveball`)

`compare_results.py` matching (impacts within 500 ms). "First" is the other device, "second" is this phone. The iPad has no lefty16 run.

| Video | S21 FE clips | iPad clips | vs iPad: in common / only iPad / only S21 FE (median, max impact gap ms) | vivo clips | vs vivo: in common / only vivo / only S21 FE (median, max ms) |
|---|---|---|---|---|---|
| lefty16 | 39 | – | – | 43 | 39 / 4 / 0 (37, 129) |
| johnnydtl29 | 43 | 43 | 42 / 1 / 1 (12.5, 216) | 42 | 41 / 1 / 2 (21, 81) |
| johnnyfo29 | 87 | 88 | 83 / 5 / 4 (9, 44) | 87 | 87 / 0 / 0 (26, 120) |
| ye40 | 180 | 169 | 164 / 5 / 16 (23, 194) | 175 | 171 / 4 / 9 (29, 171) |
| adam22 | 73 | 81 | 48 / 33 / 25 (40, 439) | 75 | 66 / 9 / 7 (42.5, 313) |

Comparison output, as printed:

```
lefty16 vs vivo:     in common 39, only vivo 4 [713.2, 839.1, 843.4, 882.2], only S21 FE 0
johnnydtl29 vs iPad: in common 42, only iPad 1 [1580.4], only S21 FE 1 [133.7]
johnnydtl29 vs vivo: in common 41, only vivo 1 [1108.3], only S21 FE 2 [133.7, 343.3]
johnnyfo29 vs iPad:  in common 83, only iPad 5 [136.7, 156.1, 159.4, 1006.7, 1398.3], only S21 FE 4 [134.9, 154.4, 157.9, 1393.8]
johnnyfo29 vs vivo:  in common 87, only vivo 0, only S21 FE 0
ye40 vs iPad:        in common 164, only iPad 5 [28.3, 1456.5, 1516.7, 1544.6, 1855.2],
                     only S21 FE 16 [4.0, 35.2, 56.6, 385.6, 637.5, 771.2, 1076.8, 1154.1, 1578.2, 1600.8, 1680.6, 1692.3, 1704.5, 1727.0, 1933.0, 2072.8]
ye40 vs vivo:        in common 171, only vivo 4 [1016.0, 1527.6, 1636.8, 2167.2], only S21 FE 9 [4.0, 35.2, 1076.8, 1246.0, 1398.7, 1548.9, 1704.5, 1727.0, 2165.3]
adam22 vs iPad:      in common 48, only iPad 33, only S21 FE 25 (lists in the compare output; many pairs sit 1–1.5 s apart, e.g. 17.0/15.9, 49.7/48.5, 81.6/82.7)
adam22 vs vivo:      in common 66, only vivo 9 [18.2, 171.5, 175.8, 258.2, 639.2, 670.2, 711.1, 1280.6, 1291.1], only S21 FE 7 [15.9, 174.5, 277.0, 709.2, 923.2, 925.4, 1240.5]
```

What this shows:

- On johnnydtl29 and johnnyfo29 the S21 FE agrees closely with both devices. On johnnyfo29 it finds exactly the vivo's 87 swings.
- The johnnyfo29 "only iPad / only S21 FE" pairs at 134.9/136.7, 154.4/156.1, 157.9/159.4 and 1393.8/1398.3 are probably the same swings with impact times 1.5–4.5 s apart, outside the 500 ms match (inferred, not checked by eye). adam22 has many pairs like that against the iPad too.
- ye40: 180 clips, the most of the three devices (iPad 169, vivo 175). 16 are only on the S21 FE against the iPad; whether they're real swings needs a review by eye (Test 5).
- adam22 (backlit silhouette) is where the devices disagree most, as it was for the vivo against the iPad (44 in common on the vivo's run).
- This is device agreement, not accuracy. No clip was checked by eye.

## Pose speed (inferred from the code and telemetry, not profiled)

Pose runs MediaPipe `pose_landmarker_lite` with no delegate set, so on the CPU (`PoseAnalyzer.kt`). The average pose fps is mostly set by the `PoseScheduler` (5 runs a second while nothing moves, every frame during motion), not by the phone's ceiling: in the camera check below the phone ran pose on every analysed frame at 19.5 a second for 30 s. The iPad's median pose time is 20 ms (ceiling about 50 a second), so in fast motion the S21 FE tops out and skips frames where the iPad keeps up. Android telemetry has no per-run pose time, so this can't be confirmed from these files; logging `pose_ms` on Android would.

## Camera check (20 Nov, before the video runs)

Folder `s20261120-224521/`. Built from `main` at `7acb1fb`, camera path `encoder_mode=default` (the direct camera-to-encoder path, before `240bd3c`), encoder `c2.qti.avc.encoder`, 1920x1080. 65 s pointed at a room with no golfer, plugged in; two clips saved with the "Test clip (last 3 s)" button.

- **Real picture, not noise:** both clips decode cleanly as 1920x1080 H.264 at about 30 fps; `camera_check_frame.png` is a frame from `test_001.mp4` (a tiled wall and a switch plate).
- **Upright:** yes (the plug cable hangs straight down).
- **Starts before the swing:** not tested; no swings were filmed, so no swing clips were saved.
- `test_002.mp4` reports `r_frame_rate=120/1` in ffprobe although it holds 100 frames in 3.34 s (about 30 fps); a metadata quirk worth a look.
- Telemetry: 1,942 frames seen in 65 s, 916 pose runs (14.1 a second average; 19.5 in the first 30 s, 10.2 in the next 30), 514 dropped, 0 lost, battery 34.8 → 35.5 °C.
- `logcat.txt` holds the SwingCapture lines.

## Not done

- **The 30-minute unplugged heat test (M6, Test 3)** hasn't been run on this phone. It should be built from current `main` so it uses the GPU relay camera path.
- Test 5 (review by eye) wasn't done, so clip correctness is unverified.
- Test 4 (upload with no network) wasn't run.

## Files

Per video: `result.json`, `swings.json`, `telemetry.csv`, `system_temps.csv`, `landmarks.csv`. Clips stay in `data/sessions/<video>/android-s21fe/` and `data/camera/android-s21fe/`, not in git.
