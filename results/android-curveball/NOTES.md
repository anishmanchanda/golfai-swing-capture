# Android results: android-curveball (vivo V2040, phone-curveball build)

Run on 15 Nov 2026 (13:01–15:22 IST) by Claude Code with `tools/run_android.py`. The phone was **plugged in over USB** the whole time, with the screen kept on, and the videos played at normal speed. These are the 4 held-out videos plus lefty16, the same files as on 14 Nov.

## Phone and code

- Phone: vivo V2040, Qualcomm SM7150, Android 13, arm64, 7.8 GB RAM (`phone.json`).
- Branch `phone-curveball` at `178228d`. It includes the vivo decoder fix (`470f584`) and the upright support (`61945da`, `03391cd`) through merge `960a7c9`. Nothing was changed locally. `:shared:test`: 57 of 57 pass (measured). The debug APK was built and installed.
- Videos: all 5 are byte-identical in size to the Mac's copies (measured), the same files as `results/android-upright`.

## Results (all measured)

Pose fps = last `pose_runs` / `elapsed_s`. Clips are counted from `result.json`. Peak temperature is the higher of the app's and the runner's battery readings. "In common", "Phone-only" and "iPad-only" come from `compare_results.py` against `results/ipad_v4`, the pre-curveball iPad build, as in earlier notes.

| Video | Length (s) | Elapsed (s) | Clips, phone | Clips, iPad | In common | Phone-only | iPad-only | Pose fps | Peak temp (°C) | thermal_status | Lost clips |
|---|---|---|---|---|---|---|---|---|---|---|---|
| johnnydtl29 | 1745 | 1746 | 42 | 39 | 39 | 3 | 0 | 6.50 | 36.6 | none | 0 |
| johnnyfo29 | 1761 | 1761 | 87 | 75 | 69 | 18 | 6 | 6.19 | 36.6 | none | 0 |
| ye40 | 2410 | 2410 | 175 | 157 | 155 | 20 | 2 | 6.39 | 36.4 | none | 0 |
| adam22 | 1328 | 1328 | 75 | 69 | 44 | 31 | 25 | 8.44 | 34.7 | none | 0 |
| lefty16 | 999 | 999 | 43 | 39 | 39 | 4 | 0 | 6.31 | 34.6 | none | 0 |

### Against the replay, the curveball iPad (`ipad_v5`) and the 14 Nov phone run

"Short-finish" = swings with `x_short_finish: true` in `swings.json`. The `ipad_v5` and 14 Nov columns use `compare_results.py` matching (impacts within 500 ms).

| Video | Phone clips | Replay clips (Mac) | Short-finish: phone | Short-finish: replay | vs `ipad_v5`: in common / iPad-only / phone-only | vs phone 14 Nov (`android-upright`): in common / only 14 Nov / only now |
|---|---|---|---|---|---|---|
| johnnydtl29 | 42 | 44 | 2 | 5 | 41 / 2 / 1 (iPad 43) | 40 / 1 / 2 |
| johnnyfo29 | 87 | 88 | 14 | 13 | 83 / 5 / 4 (iPad 88) | 71 / 1 / 16 |
| ye40 | 175 | 167 | 18 | 10 | 160 / 9 / 15 (iPad 169) | 157 / 1 / 18 |
| adam22 | 75 | 78 | 5 | 9 | 50 / 31 / 25 (iPad 81) | 62 / 4 / 13 |
| lefty16 | 43 | – | 2 | – | no `ipad_v5` run | 40 / 0 / 3 |
| **4 held-out, total** | **379** | **377** | **39** | **37** | 334 in common | |

- On the 4 held-out videos the phone made 379 clips against the replay's 377, and 39 short-finish swings against 37.
- Per video it's close for johnnyfo29 and johnnydtl29. **ye40 is +8 clips and +8 short-finish over the replay**, and adam22 is −3 clips and −4 short-finish.
  - The phone's pose comes from its own frames, at about 6–8 pose runs a second. So it isn't expected to match a replay on the iPad's pose exactly (inferred).
- Against the 14 Nov phone run, the new swings are mostly short-finish ones:
  - johnnydtl29: 2 of 2
  - johnnyfo29: 14 of 16
  - ye40: 18 of 18
  - adam22: 5 of 13
  - lefty16: 2 of 3
- A handful of 14 Nov swings are gone or moved (1, 1, 1, 4 and 0).
- adam22 again agrees least with the iPad (50 in common with `ipad_v5`), as on 14 Nov. Many of the unmatched swings were about 1–2 s apart then (see `results/android-upright/NOTES.md`).
- **All of this shows device agreement, not accuracy.** No review by eye has been done for this run.

### swings.json checks (measured)

- Present for every video, with one entry per clip: 42 / 87 / 175 / 75 / 43. The order and `top` time match `result.json`. No event has a null time.
- **Pre-roll:** every clip starts at least 750 ms before the rule's address: minimum 750–1000 ms per video, as the new 750 ms pre-roll should give. The median is about 3–4 s and the maximum 6.5 s.
  - That's because a clip can only start on a keyframe of the source video, so it usually starts earlier than 750 ms (inferred from the clip being cut from the encoded samples; not checked frame by frame).
- **Frame numbers:**
  - ye40 and lefty16: `frame` equals `t_ms × fps` within one frame.
  - johnnydtl29, johnnyfo29 and adam22: `frame` is 0 to 2 lower than `t_ms × fps`.
  - `time_base` says `frame` is the index of the nearest *decoded* frame. So that's what you'd expect if those three sources drop or repeat a few frames (inferred; not checked against the files).

## Heat and battery (plugged in, so not an M6 result)

- Peak battery temperature: 36.6°C. `thermal_status` was `none` throughout (measured).
- Battery went from 91% at the start to 100% at the end, while plugged in (measured). The phone started at 28.2°C.
- No heat stops, no INCOMPLETE videos, no lost clips. Every video's elapsed time is within 1 s of its length (measured).

## Anything odd

- Nothing failed this run. The only odd things are the ye40 excess over the replay and the adam22 disagreement with the iPad, described above.
- `telemetry.csv`'s last row can be one clip behind `result.json` (the final swing is flushed after the last row). Clip counts here come from `result.json`.

### compare_results.py output against `ipad_v4`, unedited ("first" = iPad v4, "second" = this phone)

```
== johnnydtl29
in common: 39, only first: 0, only second: 3
impact gap ms: median 16, max 76
only first (s): []
only second (s): [730.0, 732.5, 1108.3]
== johnnyfo29
in common: 69, only first: 6, only second: 18
impact gap ms: median 33, max 94
only first (s): [136.7, 140.7, 156.1, 159.4, 1006.7, 1398.3]
only second (s): [135.0, 139.9, 154.4, 157.8, 201.8, 216.4, 236.9, 262.1, 284.9, 310.4, 330.2, 458.3, 462.3, 733.1, 1194.0, 1393.9, 1582.5, 1598.3]
== ye40
in common: 155, only first: 2, only second: 20
impact gap ms: median 49, max 287
only first (s): [1398.6, 2165.3]
only second (s): [56.5, 385.6, 637.5, 771.2, 824.2, 1016.0, 1154.1, 1339.2, 1434.7, 1527.6, 1578.2, 1600.8, 1613.3, 1636.8, 1680.6, 1692.3, 1815.9, 1933.0, 2072.9, 2167.2]
== adam22
in common: 44, only first: 25, only second: 31
impact gap ms: median 63.5, max 478
only first (s): [0.5, 17.0, 134.1, 174.4, 220.9, 239.5, 277.2, 374.9, 386.3, 418.4, 438.1, 441.4, 512.5, 532.9, 555.0, 577.8, 668.9, 731.9, 899.3, 978.6, 1019.6, 1058.6, 1239.5, 1266.3, 1313.2]
only second (s): [13.7, 18.2, 48.5, 69.8, 82.8, 131.3, 175.8, 213.3, 247.8, 258.2, 376.1, 387.9, 420.0, 438.9, 442.7, 457.4, 466.1, 474.1, 513.8, 534.6, 556.2, 578.7, 639.2, 670.2, 733.7, 900.8, 964.5, 1060.4, 1155.6, 1259.4, 1302.3]
== lefty16
in common: 39, only first: 0, only second: 4
impact gap ms: median 19, max 116
only first (s): []
only second (s): [713.2, 839.1, 843.4, 882.2]
```

## Still needed for M6 (needs someone at the phone)

- **Upright camera test:** phone upright on a stand, about 5 minutes. Check that pose is upright (head above hips in `landmarks.csv`), clips play upright, and swings are found.
- **30-minute unplugged heat test (Test 3)** with this build.
