# iPad run `ipad_v5` (15 Nov, overnight): the curveball build

iPad Air 4, plugged in, each video played through the app at normal speed (`tools/run_sessions.sh`). Build: branch `phone-curveball` (short-finish swings kept, 750 ms pre-roll, `swings.json`). The iPad doesn't count for M6. No person has reviewed these clips: the "what it is" readings below are mine, from frame strips (**inferred**). Everything else is **measured**.

## Run

| Video | Minutes | Clips | Lost clips | Pose fps | Video fps |
|---|---|---|---|---|---|
| johnnydtl29 | 29.1 | 43 | 0 | 10.7 | 60 |
| johnnyfo29 | 29.3 | 88 | 0 | 12.5 | 30 |
| ye40 | 40.2 | 169 | 0 | 13.1 | 30 |
| adam22 | 22.1 | 81 | 0 | 14.8 | 60 |

## Checks (measured)

- **The device runs the rule we tested.** The Swift replay of each run's own `landmarks.csv` gives exactly the device's swings (43, 88, 169, 81 in common, impact gap 0 ms). The Swift replay matches the Kotlin one exactly (`docs/PHONE_CURVEBALL.md`).
- **`swings.json` is complete.** Every swing has all 8 events with a frame number. For every clip, `end_frame - start_frame + 1` equals the clip's frame count (ffprobe). No problems on any of the 381 swings.

## Against the previous iPad run (`ipad_v4`), `compare_results.py`

| Video | v4 | v5 | In common | Only v4 | Only v5 |
|---|---|---|---|---|---|
| johnnydtl29 | 39 | 43 | 39 | 0 | 4 |
| johnnyfo29 | 75 | 88 | 74 | 1 | 14 |
| ye40 | 157 | 169 | 157 | 0 | 12 |
| adam22 | 69 | 81 | 59 | 10 | 22 |

- johnnyfo29's one "v4 only" (140.7 s) is the same clip as v5's 139.9 s, with impact placed differently. The frames show arm swings and stretching, not a golf swing, in both runs.
- adam22 (backlit silhouette) changes most between runs because its pose is noisy. 7 of its "only" entries are the same swing in both runs with impact 0.7–1.6 s apart (230.4/231.8, 277.2/278.0, 374.9/376.2, 438.1/438.8, 441.4/442.9, 555.0/556.1, 1239.5/1241.1).

## What the new clips are (inferred, my reading of the frames)

**From the short-finish check** (swings new versus v4):

| Video | New | Real shots or full swings | Practice swings | Not swings | Unclear |
|---|---|---|---|---|---|
| johnnydtl29 | 4 | 0 | 2 (730.1, 732.2) | 2 (343.3 club lift; 1580.4 arm swing, no club) | 0 |
| johnnyfo29 | 13 | 11 (all 10 I'd listed as missed, plus 1582.5) | 0 | 0 | 2 (216.3, 462.3) |
| ye40 | 10 | 7 (1434.6, 1456.5, 1516.7, 1544.6, 1548.9, 1613.3, 1815.7) | 2 (824.2, 1246.1) | 1 (28.3, standing) | 0 |
| adam22 | 7 | 2 (13.6, 49.7) | 0 | 5 (131.0, 295.1, 454.7, 474.0, 1160.6) | 0 |
| **Total** | **34** | **20** | **4** | **8** | **2** |

- **24 real or practice swings added, 8 that aren't swings, 2 unclear.** Without adam22: 22 against 3.
- adam22 also has 3 short-finish swings that v4 found as ordinary swings (231.9, 278.0, 1241.1): the same swings, with different pose.

**Not from the change (pose differed between runs):**

- ye40:
  - New 1339.2: a real swing I'd listed as missed.
  - New 1855.2: walking past the camera to the ball basket. Not a swing.
- adam22, new:
  - 81.6: the clip holds the real swing at 82.8 s, but its events are timed before it.
  - 213.2, 457.0, 1132.2: real swings I'd listed as missed.
  - 259.3, 519.5, 1147.8, 1192.5: a waggle, walking and bending, standing at address. Not swings.
- adam22, lost:
  - 1198.7: a real full swing.
  - 978.6: bending to tee up, so v4's clip was false.
  - 1266.3: unclear.

## Not done

- No person has checked these readings. The owner's blind check (`data/swing_check/`, 52 clips) is the measured version.
- Event times in `swings.json` are not re-scored here. They use the offsets measured in `results/swingnet_ft/rule_event_times.md`.
- Battery and heat on a plugged-in iPad don't count.
