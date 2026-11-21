# Android results: android-v2040 (vivo V2040)

Run overnight on 8 Nov 2026 (02:45–06:02 IST) by Claude Code, unattended, following [docs/ANDROID_TESTS.md](../../docs/ANDROID_TESTS.md) Test 0 and Test 2. Tests 3–5 (unplugged heat test, upload, review by eye) were **not** done.

## Phone

| | |
|---|---|
| Model | vivo V2040 (`ro.product.model`) |
| SoC | Qualcomm SM7150 (`ro.soc.model`), board platform sm6150 |
| Android | 13, arm64-v8a |
| RAM | 7.8 GB |

Plugged in over USB the whole time, screen kept on with `adb shell svc power stayon usb`.

## Code used

- Branch `swing-rule-v5` at `45f3d51`, plus **one local fix**: commit `891894a` "Decode file tests to CPU images on vivo V2040", which is the parent of this results commit. `Settings.kt` was not changed.
- **Why the fix was needed (measured):** the unmodified build aborted on the first frame of every file test. logcat: `JNI DETECTED ERROR IN APPLICATION: non-zero capacity for nullptr pointer` in `ImageReader$SurfaceImage.nativeCreatePlanes`, called from `PoseAnalyzer.smallLuma`. The hardware decoder's buffers, rendered straight into the analysis `ImageReader`, came back with null CPU planes. The same crash happened with `--es analysis 1920x1080`, so it isn't the scaling.
- **What the fix does:** `FileSource` decodes to CPU-readable flexible-YUV images, scales each to the analysis size (960x540, nearest pixel) and queues it into the same `ImageReader` through an `ImageWriter`. Wall-clock pacing and newest-frame-wins dropping are unchanged.
- **Caveats of the fix (inferred, not measured):** the per-frame copy runs on the CPU alongside pose, so pose fps may be a little lower than an unmodified pipeline would give on this phone. Nearest-pixel scaling also differs from the GPU scaler other devices use, so pose input differs slightly. The camera path (`CameraSource`) is untouched and wasn't tested here.

## Pose rate and clips

Pose fps = last row `pose_runs / elapsed_s` in each `telemetry.csv`. All six ran at normal speed: `elapsed_s` matches the video length to within 1 s.

| Video | Length (s) | Pose fps | Frames analysed/s | Frames dropped | Clips (phone) | Clips (iPad v4) | Lost clips |
|---|---|---|---|---|---|---|---|
| lefty16 | 999 | 6.35 | 15.7 | 48% | 39 | 39 | 0 |
| pro27 | 1650 | 6.76 | 15.1 | 50% | 78 | 77 | 0 |
| hcp15 | 1557 | 6.34 | 14.6 | 42% | 50 | 58 | 0 |
| korda24 | 1440 | 6.61 | 16.7 | 33% | 48 | 57 | 0 |
| rory40 | 2418 | 7.56 | 14.8 | 50% | 82 | 76 | 0 |
| raw44 | 2670 | 6.78 | 15.0 | 50% | 130 | 151 | 0 |
| **Total** | | | | | **427** | **458** | |

- Pose fps is above the 5 fps stop line on every video, so all six were run. It's below 10 fps everywhere, which the guide says may hurt detection.
- Per pose run, from logcat early in a run: bitmap conversion about 20 ms, pose about 80 ms.

## Compared with the iPad (v4)

Output of `python tools/compare_results.py results/ipad_v4/<video>/result.json results/android-v2040/<video>/result.json`, unedited. "first" is the iPad and "second" is this phone. Swings are matched when impacts are within 500 ms.

```
== lefty16
in common: 39, only first: 0, only second: 0
impact gap ms: median 33, max 144
only first (s): []
only second (s): []
== pro27
in common: 71, only first: 6, only second: 7
impact gap ms: median 44, max 208
only first (s): [41.4, 133.0, 607.5, 966.2, 1327.4, 1422.4]
only second (s): [13.5, 475.6, 788.6, 964.5, 969.1, 1326.3, 1420.9]
== hcp15
in common: 49, only first: 9, only second: 1
impact gap ms: median 59, max 352
only first (s): [7.4, 206.4, 365.6, 592.7, 961.7, 1093.8, 1279.4, 1398.6, 1515.1]
only second (s): [166.1]
== korda24
in common: 45, only first: 12, only second: 3
impact gap ms: median 83, max 283
only first (s): [72.6, 89.0, 102.3, 136.0, 440.9, 893.3, 1040.7, 1071.9, 1099.2, 1126.8, 1307.7, 1409.9]
only second (s): [103.4, 1191.3, 1194.1]
== rory40
in common: 70, only first: 6, only second: 12
impact gap ms: median 32.0, max 210
only first (s): [358.5, 625.0, 874.1, 1565.8, 1840.3, 1997.6]
only second (s): [191.5, 702.2, 733.7, 806.7, 1037.7, 1357.9, 1360.6, 1949.4, 1953.0, 2060.7, 2079.3, 2235.1]
== raw44
in common: 66, only first: 85, only second: 64
impact gap ms: median 202.5, max 490
only first (s): [19.9, 30.9, 53.0, 64.8, 89.9, 118.4, 139.3, 151.2, 163.5, 190.6, 202.7, 212.7, 223.7, 235.4, 259.1, 327.1, 349.0, 371.8, 382.3, 404.1, 425.4, 438.0, 453.0, 466.2, 479.3, 514.8, 525.2, 536.9, 548.6, 574.1, 585.1, 607.3, 642.6, 654.6, 666.9, 680.9, 693.7, 703.4, 745.6, 765.0, 792.9, 816.3, 839.6, 851.4, 864.3, 876.5, 890.5, 903.1, 913.4, 938.4, 1000.8, 1069.1, 1077.1, 1100.5, 1161.8, 1186.8, 1235.0, 1241.6, 1270.7, 1381.1, 1533.7, 1590.4, 1660.1, 1683.1, 1710.5, 1764.7, 1775.9, 1798.3, 1831.8, 1842.0, 1865.1, 1875.2, 2013.8, 2025.8, 2075.1, 2101.1, 2221.7, 2285.7, 2339.3, 2370.3, 2385.4, 2395.4, 2443.6, 2450.2, 2479.5]
only second (s): [20.5, 31.4, 53.6, 65.4, 90.6, 119.0, 140.0, 151.8, 164.2, 191.4, 203.4, 213.3, 224.4, 259.7, 327.7, 372.5, 383.0, 426.1, 438.6, 453.7, 466.7, 479.9, 515.4, 525.8, 537.5, 549.2, 563.6, 574.7, 585.6, 608.0, 643.2, 655.2, 667.6, 703.9, 746.2, 755.4, 765.6, 840.2, 864.9, 877.1, 891.2, 914.1, 939.0, 1077.7, 1101.1, 1131.3, 1162.3, 1227.0, 1242.2, 1534.4, 1564.8, 1591.0, 1765.3, 1798.9, 1832.4, 1842.6, 2014.3, 2101.7, 2286.2, 2339.9, 2386.1, 2396.2, 2450.7, 2551.5]
```

This shows the two devices agree or disagree. It doesn't show that either is right; Test 5 (review by eye) wasn't done.

**raw44 pattern (diagnostic, inferred):** many raw44 "only first" and "only second" times come in pairs about 0.6 s apart, for example 19.9 s on the iPad and 20.5 s here, or 30.9 / 31.4. That's just beyond the tool's 500 ms window.
- Re-running the same matching with a 1000 ms window, for this note only and not part of the tool, gives raw44: 124 in common, 27 iPad-only, 6 phone-only, median impact gap 441 ms.
- So most raw44 differences look like the same swings with impact placed about 0.4–0.6 s apart, not different swings.
- Example, swing 1: iPad top 19833 / impact 19884; phone top 19900 / impact 20490.
- Why impact differs this much on raw44 only isn't known. The other five videos are unchanged with the wider window. No threshold was changed.

## Heat and battery (plugged in, so not an M6 result)

| Video | Peak battery temp (°C, app) | Peak (°C, system, runner) | thermal_status | Battery % start → end |
|---|---|---|---|---|
| lefty16 | 33.1 | 33.1 | none | 68 → 68 |
| pro27 | 34.2 | 34.2 | none | 70 → 72 |
| hcp15 | 34.4 | 34.4 | none | 68 → 68 |
| korda24 | 33.6 | 33.6 | none | 68 → 68 |
| rory40 | 34.5 | 34.5 | none | 68 → 68 |
| raw44 | 34.3 | 34.3 | none | 68 → 70 |

The runner's heat stop (45 °C or critical thermal status) never triggered.

## Fetch

`python tools/run_android.py fetch` downloaded all six videos. **No size warnings**: every file matched the Mac's copy byte for byte. yt-dlp 2026.10.26 warned "No supported JavaScript runtime could be found ... some formats may be missing", but the sizes matched anyway.

## What failed, was retried, or was decided without the owner

1. **Runner couldn't find adb (setup, no phone run).** The Python used (3.15 from `AppData\Local\Python`, sandboxed) can't see `AppData\Local\Android\Sdk`. So `platform-tools` was copied to `C:\Users\kesha\adb-platform-tools` and `ADB` pointed at it. No code change.
2. **lefty16 attempt 1, unmodified app: INCOMPLETE (stopped)** after about 30 s with 0 frames analysed, because of the decoder crash above. The partial result was thrown away. The decoder fix was made, a 60 s trial was run and deleted, then lefty16 was rerun from scratch and finished.
3. After the fix, no video was INCOMPLETE and no heat stops happened, so no other retries were needed.
4. `local.properties` was created with `sdk.dir=C:/Users/kesha/AppData/Local/Android/Sdk` (forward slashes; the escaped-backslash form broke the build). It's git-ignored.
5. Shared tests: 55 tests, 0 failures (`:shared:test`). Debug APK built and installed with `adb install -r -g`.
6. Clips are in `data/sessions/<video>/android-v2040/clips/` (427 files) and are not committed.

## Review by eye (partial, in progress)

Keshav is watching the review videos (`tools/make_review.py <video> android-v2040`). Notes are in `<video>/review.txt`. So far only lefty16 and part of pro27 have been watched. This is the app's own output checked by eye, not blind labelling, and it can't measure timing error.

| Video | False clips | Missed swings | Unsure | Notes |
|---|---|---|---|---|
| lefty16 | 0 so far | 0 so far | 1 | 03:43 in leftovers: a little movement right after clip 11 ends (03:43.7). Likely the tail of clip 11, not a separate swing; whether clip 11 is cut off is not yet checked |
| pro27 | 1 so far (clip 1) | not yet checked | 0 | clip 1 (00:10.6 to 00:16.4): no swing. It's phone-only (the iPad has no swing there), with confidence 0.59 and no mid-backswing or mid-downswing events |

The other four videos haven't been reviewed yet.

## Not done

- Test 3, the 30-minute unplugged heat test for M6. It needs a person: unplugging and a stand.
- Test 4, upload with no network.
- Test 5, review by eye: started (see above), not finished.
