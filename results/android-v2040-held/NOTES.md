# Android results: android-v2040-held (vivo V2040, 4 held-out videos)

Run on 13–14 Nov 2026 (23:03–01:06 IST) by Claude Code, following [docs/ANDROID_TESTS.md](../../docs/ANDROID_TESTS.md) Test 0 and Test 2.

**Headline:** all 4 held-out videos are **upright (portrait)**: johnnydtl29, johnnyfo29 and ye40 are 1080×1920, and adam22 is 608×1080. The Android app on this branch is **landscape-only**, and it fails on them: **0 swings in common with the iPad on every video** (measured). The upright fix is on branch `android-upright`, and its results will be in `results/android-upright/`.

## Phone and code

- Phone: vivo V2040, Qualcomm SM7150, Android 13, arm64, 7.8 GB RAM (`phone.json`). Plugged in over USB, screen kept on.
- Branch `android-v2040-held`:
  - `events-v6` at `e12ae17`, plus a cherry-pick of the vivo decoder fix (`891894a`, here `594fd8b`, "Decode file tests to CPU images on vivo V2040").
  - The app crashes on the first frame without the fix (measured on 8 Nov; see `results/android-v2040/NOTES.md`).
  - The Android code (`app/`, `shared/`) on `events-v6` is identical to `swing-rule-v5`; the diff is empty (measured). `Settings.kt` is untouched.
- Shared tests: 55 passed, 0 failed (measured). Debug APK built and installed.

## Why these results fail (inferred from the code, confirmed by the numbers)

- `MainActivity.kt` says "landscape only", and `DESIGN.md` D19 lists upright phones as not supported.
- The file test passes rotation 0 and a fixed **960×540** analysis size. So a 1080×1920 frame is squeezed into a landscape frame, and the golfer is stretched sideways about 3.2×.
- Pose still finds a person: over 10,000 landmark rows per video (measured). But the swing rule almost never fires, and none of the clips it does make match an iPad swing.
- This isn't caused by the decoder fix. The original surface path also scales to the full 960×540 (inferred from the code; not run on this phone, because it crashes there).

## Results (all measured)

Pose fps = last `pose_runs` / `elapsed_s` in `telemetry.csv`. Clips are counted from `result.json`. Peak temperature is the higher of the app's and the runner's battery readings.

| Video | Length (s) | Elapsed (s) | Clips, phone | Clips, iPad | In common | Phone-only | iPad-only | Pose fps | Peak temp (°C) | thermal_status | Lost clips |
|---|---|---|---|---|---|---|---|---|---|---|---|
| johnnydtl29 | 1745 | 1764 | 6 | 39 | 0 | 6 | 39 | 8.05 | 37.4 | none | 0 |
| johnnyfo29 | 1761 | 1761 | 2 | 75 | 0 | 2 | 75 | 6.59 | 37.3 | none | 0 |
| ye40 | 2410 | 2410 | 1 | 157 | 0 | 1 | 157 | 6.78 | 35.4 | none | 0 |
| adam22 | 1328 | 1329 | 9 | 69 | 0 | 9 | 69 | 9.04 | 36.1 | none | 0 |

- **Swings in common: 0 / 0 / 0 / 0.** The phone made 18 clips across the four videos; the iPad made 340.
- **Wall clock:**
  - johnnydtl29 took 1764 s for a 1745 s video, 19 s (1.1%) longer than real time (measured). It's the only 60 fps 1080×1920 video. Most likely the decode and copy to the analysis size couldn't keep up at times (inferred).
  - The other three are within 1 s of the video length (measured).
- **Heat:** the peak was 37.4°C (johnnydtl29) and `thermal_status` was `none` throughout (measured). The battery went from 65% to 72% while plugged in. This was a plugged-in run, so it isn't an M6 result.

### compare_results.py output, unedited ("first" = iPad v4, "second" = this phone)

```
== johnnydtl29
in common: 0, only first: 39, only second: 6
only first (s): [24.0, 41.3, 55.6, 71.3, 85.6, 101.4, 119.3, 138.3, 152.8, 174.2, 194.8, 217.2, 231.9, 250.2, 270.9, 293.6, 462.2, 476.7, 499.0, 577.3, 588.8, 746.6, 760.7, 779.1, 797.5, 1327.0, 1342.1, 1360.2, 1380.9, 1401.8, 1417.1, 1436.3, 1462.0, 1500.2, 1524.7, 1544.7, 1563.9, 1706.8, 1723.8]
only second (s): [383.2, 580.7, 992.4, 1123.3, 1137.2, 1740.9]
== johnnyfo29
in common: 0, only first: 75, only second: 2
only first (s): [136.7, 140.7, 156.1, 159.4, 358.6, 375.5, 399.0, 436.4, 465.9, 480.1, 494.9, 516.2, 571.9, 594.4, 616.7, 638.9, 659.0, 698.3, 720.0, 735.7, 755.1, 769.6, 788.9, 800.7, 836.5, 850.3, 870.5, 887.2, 901.3, 919.4, 947.3, 960.5, 972.3, 988.6, 1006.7, 1038.9, 1075.4, 1089.1, 1098.7, 1117.8, 1163.6, 1179.7, 1196.7, 1214.5, 1233.2, 1254.8, 1271.4, 1292.8, 1315.6, 1336.4, 1358.0, 1376.1, 1398.3, 1404.5, 1410.1, 1420.9, 1433.6, 1440.3, 1452.1, 1466.7, 1484.7, 1500.3, 1514.5, 1527.7, 1549.5, 1568.9, 1585.2, 1601.1, 1633.6, 1647.6, 1660.7, 1675.3, 1693.1, 1713.8, 1730.4]
only second (s): [139.9, 1702.0]
== ye40
in common: 0, only first: 157, only second: 1
only first (s): [45.2, 59.7, 71.9, 82.6, 94.8, 108.5, 118.2, 130.2, 144.3, 153.9, 163.9, 188.4, 201.4, 210.3, 220.7, 234.7, 247.9, 257.9, 268.2, 277.5, 287.0, 322.4, 333.1, 348.7, 370.1, 389.5, 404.1, 416.9, 428.9, 446.1, 459.4, 496.0, 508.6, 527.1, 539.3, 553.0, 567.4, 577.4, 590.0, 605.1, 651.4, 662.5, 678.3, 693.5, 710.5, 728.2, 743.6, 761.6, 776.9, 813.1, 828.4, 844.5, 857.9, 867.9, 883.7, 898.5, 911.9, 925.3, 937.0, 967.3, 980.0, 994.7, 1008.8, 1025.8, 1037.9, 1050.0, 1065.8, 1080.6, 1089.3, 1118.8, 1130.5, 1136.5, 1143.5, 1157.6, 1171.3, 1185.3, 1195.3, 1203.5, 1211.9, 1220.7, 1252.6, 1263.5, 1280.1, 1293.7, 1307.9, 1323.8, 1353.8, 1367.1, 1379.9, 1394.7, 1398.6, 1410.1, 1423.8, 1440.1, 1459.9, 1484.3, 1505.5, 1530.3, 1554.0, 1582.1, 1594.4, 1605.8, 1617.5, 1629.5, 1640.7, 1650.1, 1659.9, 1672.5, 1685.0, 1696.8, 1708.4, 1722.2, 1749.6, 1760.6, 1772.4, 1784.1, 1795.2, 1809.0, 1820.5, 1832.5, 1845.8, 1868.8, 1879.9, 1911.1, 1924.3, 1938.6, 1951.2, 1965.0, 1979.9, 1992.2, 2004.9, 2021.2, 2035.6, 2048.3, 2064.0, 2076.4, 2088.7, 2115.3, 2128.8, 2141.3, 2153.1, 2165.3, 2178.9, 2191.2, 2205.8, 2220.1, 2233.0, 2264.6, 2281.2, 2294.8, 2308.9, 2323.9, 2338.1, 2354.7, 2368.8, 2383.8, 2401.1]
only second (s): [1106.4]
== adam22
in common: 0, only first: 69, only second: 9
only first (s): [0.5, 17.0, 25.2, 37.4, 55.5, 134.1, 141.6, 144.5, 162.0, 171.3, 174.4, 181.5, 198.0, 220.9, 230.4, 239.5, 267.3, 277.2, 284.5, 297.2, 304.7, 346.5, 357.4, 374.9, 386.3, 391.1, 400.5, 418.4, 438.1, 441.4, 505.9, 512.5, 532.9, 548.1, 555.0, 577.8, 603.3, 626.3, 649.6, 668.9, 692.1, 711.0, 731.9, 754.7, 856.3, 877.5, 899.3, 919.0, 937.0, 941.6, 978.6, 986.8, 1011.4, 1019.6, 1039.3, 1058.6, 1088.1, 1142.4, 1172.0, 1185.3, 1198.7, 1217.4, 1229.8, 1239.5, 1246.1, 1266.3, 1280.1, 1291.0, 1313.2]
only second (s): [560.9, 873.5, 1041.8, 1092.7, 1202.9, 1209.5, 1220.9, 1232.4, 1271.4]
```

## Download (fetch)

1. **The first fetch gave 480p for three videos** (measured).
   - johnnydtl29, johnnyfo29 and ye40 came down as YouTube format 135, 480×854 at 30 fps: 94,569,355 / 97,817,922 / 131,770,682 bytes.
   - The runner printed size warnings against the Mac's copies (631,934,439 / 419,000,627 / 510,737,893).
   - adam22 matched exactly (241,009,786).
2. **Cause:** the runner's old format filter, `bestvideo[vcodec^=avc1][height<=1080]`. A 1080p portrait video is 1920 tall, so the filter excluded the full-resolution stream. (Fixed upstream in `1bc3ec3` on `events-v6`, which uses height ≤ 1920 and width ≤ 1920. Not pulled mid-run.)
3. **Not the cause:**
   - yt-dlp also warned that it had no JavaScript runtime. I installed deno 2.9.8 and the yt-dlp-ejs 0.8.0 solver scripts.
   - The warnings went away, but the format was still 135.
4. **Replacement:** I downloaded the 1080×1920 streams by hand with `yt-dlp -f`: format **299** for johnnydtl29 (60 fps) and **137** for johnnyfo29 and ye40. All three are **byte-identical** in size to the Mac's copies (measured), so the comparison with the iPad uses the same video files.

## Other things that happened

- `local.properties` was recreated (git-ignored). adb comes from `C:\Users\kesha\adb-platform-tools` because the sandboxed Python can't see `AppData\Local`. deno is copied to `C:\Users\kesha\deno-bin` for the same reason.
- No video was INCOMPLETE. There were no heat stops and no lost clips (measured).
- Clips and videos are in `data/` and not committed.

## Not done here

- Review by eye of these clips. With 0 in common, the problem is the orientation, not individual clips.
- Heat test (Test 3): to be run with the `android-upright` build.
