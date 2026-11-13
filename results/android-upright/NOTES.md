# Android results: android-upright (vivo V2040, upright support)

Run on 14 Nov 2026 (01:18–03:39 IST) by Claude Code, with the phone plugged in, the screen on and videos at normal speed. This is the code on branch `android-upright`, run on the 4 held-out portrait videos, plus lefty16 as a landscape regression check.

**Headline (measured):** with upright support, the 4 portrait videos go from **0 swings in common with the iPad** on the landscape-only build to **304 of 340**. lefty16 (landscape) is unchanged: 39 of 39, the same as on 8 Nov. Still not done: the upright camera test and the heat test, which need Anish at the phone.

## Code (branch `android-upright`)

Three commits on top of `events-v6` (`1bc3ec3`). `shared/`, `Settings.kt` and the swing rule are unchanged, and `:shared:test` passes 55 of 55 (measured).

1. `470f584`: the vivo decoder fix, cherry-picked from `891894a` (`FileSource.kt`). It decodes to CPU images, scales them to the analysis size and queues them into the analysis `ImageReader` (see `results/android-v2040/NOTES.md`).
2. `61945da`: `MainActivity.kt`.
   - **File input:** when there's no `--es analysis`, the app reads the video's width, height and rotation tag with `MediaMetadataRetriever`.
     - The analysis size keeps the *stored* frame's shape with the long side 960: 1080×1920 gives 540×960, 608×1080 gives 540×960, 1920×1080 gives 960×540.
     - The rotation tag is passed on instead of 0. It turns pose upright and goes into each clip's orientation hint.
     - `--es analysis` still overrides the size. Missing metadata falls back to 960×540 with rotation 0.
   - **Camera:** with the screen locked to landscape, display rotation can't see an upright phone. So the phone's orientation now comes from the accelerometer at Start, using the same formula as `OrientationEventListener`, and is combined with the sensor orientation through the existing `captureRotation`.
     - It falls back to display rotation if there's no reading or the phone is lying flat.
     - It logs `sensor=… display=… device=… rotation=…`.
     - The activity stays locked to landscape.
3. `03391cd`: `PoseAnalyzer.kt`. The hitting-area crop is turned upright in the app with an Android `Matrix`, clockwise, and MediaPipe gets rotation 0. At rotation 0 the crop goes through unchanged.
   - **Why (measured):** I tried `61945da` alone first, on 20 s test files. These were cut from lefty16 03:35–03:55, with the frames physically turned and then tagged back upright.
     - The rotation-90 file gave no swing, with shoulders and hips collapsed to one point.
     - The rotation-270 file also gave no swing.
     - The untouched file gave the swing.
     - MediaPipe's own rotation option didn't put the landmarks on the golfer, and mapping its output back fixed 270 but not 90.
   - **After the fix (measured):**
     - All three files find the swing.
     - Every pose sample has the shoulders above the hips: 127/127, 119/119 and 120/120 rows.
     - Landmarks agree within about 10 px. Shoulders at about 7.0 s: rot0 (570, 156), up90 (570, 146), up270 (569, 147).
     - Saved clips keep the source's rotation tag and play upright.
     - The 0.39 s impact difference between the untouched and re-encoded test files matches 12 pre-roll frames that the re-encode dropped (613 against 601 frames). So it comes from the test files (inferred).

Review: Anish's Claude reviewed `61945da` (`results/android-upright-review.md` on `events-v6`, commit `eed4feb`) and found no blocking problems. **`03391cd` was added after that review and hasn't been reviewed.**

The app's log on the phone confirmed the analysis size was picked automatically, with no `--es analysis` given (measured): `video 1080x1920 rotation=0 analysis=540x960` for johnnydtl29, and `video 608x1080 rotation=0 analysis=540x960` for adam22.

## Results (all measured)

Pose fps = last `pose_runs` / `elapsed_s`. Clips are counted from `result.json`. Peak temperature is the higher of the app's and the runner's battery readings. "In common", "Phone-only" and "iPad-only" come from `compare_results.py` against `results/ipad_v4`.

| Video | Length (s) | Elapsed (s) | Clips, phone | Clips, iPad | In common | Phone-only | iPad-only | Pose fps | Peak temp (°C) | thermal_status | Lost clips |
|---|---|---|---|---|---|---|---|---|---|---|---|
| johnnydtl29 | 1745 | 1746 | 41 | 39 | 39 | 2 | 0 | 6.37 | 36.5 | none | 0 |
| johnnyfo29 | 1761 | 1761 | 72 | 75 | 69 | 3 | 6 | 6.34 | 36.4 | none | 0 |
| ye40 | 2410 | 2410 | 158 | 157 | 155 | 3 | 2 | 6.44 | 35.5 | none | 0 |
| adam22 | 1328 | 1328 | 66 | 69 | 41 | 25 | 28 | 8.30 | 36.8 | none | 0 |
| lefty16 | 999 | 999 | 40 | 39 | 39 | 1 | 0 | 6.28 | 36.8 | none | 0 |

- **Total for the 4 portrait videos:** 337 phone clips against 340 on the iPad; 304 in common, 33 phone-only, 36 iPad-only.
- **Wall clock:** every video's elapsed time is within 1 s of its length. johnnydtl29, the 60 fps video, ran 19 s late on the landscape-only build (1764 s); this time it took 1746 s.
- **Heat:** the peak was 36.8°C and `thermal_status` was `none` throughout. The battery went from 73% to 80% while plugged in. This was a plugged-in run, so it isn't an M6 result.

### Landscape-only build against upright build (all measured)

| Video | iPad clips | Landscape-only: clips / in common | Upright: clips / in common |
|---|---|---|---|
| johnnydtl29 | 39 | 6 / 0 | 41 / 39 |
| johnnyfo29 | 75 | 2 / 0 | 72 / 69 |
| ye40 | 157 | 1 / 0 | 158 / 155 |
| adam22 | 69 | 9 / 0 | 66 / 41 |
| lefty16 (landscape) | 39 | 39 / 39 (8 Nov, `results/android-v2040`) | 40 / 39 |

The landscape-only figures for the four portrait videos are from 13 Nov (`results/android-v2040-held`).

**lefty16 regression (measured):** against the 8 Nov phone run, the upright build has the same 39 swings plus 1 more phone clip (843.4 s), with a median impact difference of 14 ms (max 156 ms). Pose fps was 6.28, against 6.35 on 8 Nov.

### Where the phone and iPad disagree

- **adam22 is the weak one: 41 of 69 in common** (measured).
  - Many unmatched swings come in pairs about 1–2 s apart, for example 374.9/376.1 s, 532.9/534.7 s and 899.3/900.9 s.
  - With a wider matching window, as a diagnostic only (not part of `compare_results.py`):
    - 1 s window: 44 in common.
    - 2 s window: 54 in common, with 15 iPad-only and 12 phone-only left.
  - So part of the gap looks like the two devices placing impact differently on this video, not missing swings (inferred). adam22 is the backlit silhouette video, which may be why (inferred; not checked).
- **johnnyfo29:** 3 of the 6 iPad-only swings have a phone clip about 1.7 s earlier: 136.7/135.0 s, 140.7/139.0 s and 156.1/154.4 s (measured). They may be the same swings (inferred).
- **This shows device agreement, not accuracy.** No review by eye has been done for this run.

### compare_results.py output, unedited ("first" = iPad v4, "second" = this phone)

```
== johnnydtl29
in common: 39, only first: 0, only second: 2
impact gap ms: median 24, max 80
only first (s): []
only second (s): [732.5, 1735.6]
== johnnyfo29
in common: 69, only first: 6, only second: 3
impact gap ms: median 32, max 114
only first (s): [136.7, 140.7, 156.1, 159.4, 1006.7, 1398.3]
only second (s): [135.0, 139.0, 154.4]
== ye40
in common: 155, only first: 2, only second: 3
impact gap ms: median 49, max 239
only first (s): [1398.6, 2165.3]
only second (s): [4.2, 637.5, 1339.2]
== adam22
in common: 41, only first: 28, only second: 25
impact gap ms: median 63, max 407
only first (s): [0.5, 17.0, 134.1, 171.3, 220.9, 239.5, 277.2, 374.9, 386.3, 418.4, 438.1, 441.4, 512.5, 532.9, 548.1, 555.0, 577.8, 649.6, 668.9, 731.9, 899.3, 978.6, 1019.6, 1058.6, 1239.5, 1266.3, 1280.1, 1291.0]
only second (s): [48.5, 69.8, 82.8, 131.3, 169.6, 213.3, 247.8, 258.7, 376.1, 387.8, 420.2, 438.9, 457.4, 466.1, 513.8, 534.7, 556.2, 578.7, 648.6, 733.7, 900.9, 964.5, 1060.3, 1155.6, 1259.3]
== lefty16
in common: 39, only first: 0, only second: 1
impact gap ms: median 42, max 158
only first (s): []
only second (s): [843.4]
```

## Known limits (not fixed)

- **Hitting-area preview mismatch on an upright phone:** the preview stays in landscape. So a hitting area dragged on it while the phone is upright won't line up with the turned frame. The default full frame is fine. Inferred from the code; not tested.
- **Orientation is read once, at Start.** Turning the phone during a session isn't handled.
- **The camera path is untested on the phone.** The accelerometer orientation hasn't been measured yet; that's the upright camera test.

## Other notes

- Downloads: the 4 held-out videos are the full-resolution files, byte-identical to the Mac's copies (formats 299/137/137 downloaded by hand, plus the runner's adam22; see `results/android-v2040-held/NOTES.md`). lefty16 was re-downloaded with the runner, and its size matches the Mac's copy exactly (measured).
- No video was INCOMPLETE. There were no heat stops and no lost clips (measured).
- Clips and videos stay in `data/` and aren't committed.

## Still to do (needs Anish at the phone)

- **Upright camera test:** phone upright on a stand, about 5 minutes. Check that pose is upright (head above hips in `landmarks.csv`), clips play upright, and swings are found.
- **Heat test (Test 3):** 30 minutes unplugged, filming, with this build. Record battery used, peak temperature, thermal status and pose fps, and check that one clip is upright and starts before the swing.
