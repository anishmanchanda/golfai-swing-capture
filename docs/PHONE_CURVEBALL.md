# Phone changes for the curveball (branch `phone-curveball`, 15 Nov)

Includes Keshav's upright build (`android-upright`, merged in).

## What changed

| Change | Where | Evidence |
|---|---|---|
| Short-finish swings kept: a swing whose hands don't rise again after impact still counts if its top was ≥ 0.95 torso lengths above address. Confidence × 0.5, `x_short_finish: true` | `SwingDetector.kt`, `Settings.shortFinishTopRise` | `results/swingnet_ft/short_finish_signal.md`: held-out videos 7 real against 6 false; GolfAI's 11 Nov reply counts short-finish swings |
| Clip keeps 750 ms before the rule's address (was 250 ms) | `Settings.prePadMs` | Rule address is ~300 ms after a person's mark; 2 blind addresses fell on a clip's first frame |
| New `swings.json` next to `result.json`: all 8 events with `t_ms`, `frame`, `confidence`, `status`; real zero-based frame numbers from every recorded frame's time; nulls with a `_reason`; our own fields prefixed `x_`; a separate `review` block | `ResultFile.kt` (`toSwingsJson`), `CaptureSession.kt` | Unit test in `PipelinePartsTest` |
| Event times in `swings.json` are corrected from the rule's anchors (address −266 ms, impact +33 ms, finish = impact + 674 ms, plus toe-up, mid-backswing, mid-downswing, mid-follow-through). Top is the rule's own. Each event's confidence is its measured within-2-frames rate | `ResultFile.kt` (`EVENTS`) | `results/swingnet_ft/rule_event_times.md` |

`result.json` is unchanged apart from the new swings, so `compare_results.py` and the other tools still work. It keeps the rule's raw times.

## Checked on the Mac (measured)

- `:shared:test`: 57 tests pass. `:app:compileDebugKotlin` builds.
- The Kotlin rule replayed on the iPad's pose for the 4 held-out videos gives the same short-finish count as the Python copy, except one swing on ye40: johnnyfo29 88 (13 short-finish), johnnydtl29 44 (5), ye40 167 (10, Python 11), adam22 78 (9).

## Keshav: please rerun on the phone

1. Build `phone-curveball` and run the 4 held-out videos plus lefty16 with `tools/run_android.py`, at normal speed. It now also pulls `swings.json`.
2. Push the results to a `results/...` branch. I'll compare clip counts with the replay above and check `swings.json` frames against the clips.
3. Still needed for M6: the upright camera test and the 30-minute unplugged heat test.

## iPhone / iPad (B4)

The Swift copy has the same three changes (`ios/Core/SwingCore.swift`, `ios/App/Pipeline.swift`). The Swift replay gives exactly the same swings and event times as the Kotlin replay on the 4 videos (measured: 88/44/167/78 in common, 0 differences). An iPad run (`ipad_v5`) started on 15 Nov.

## Blind check for the owner

`python3 tools/make_swing_check.py <replay dir>` cuts 52 clips (the 37 short-finish swings plus 15 ordinary ones, shuffled) into `data/swing_check/`. Open `index.html` in Chrome, answer shot / practice / not a swing / can't tell, press Download, then score with `--score`.

**Result (15 Nov, measured):** 31 of the 37 short-finish swings are real (8 shots, 23 practice swings) and 6 are not swings, 4 of them on adam22. All 15 ordinary swings were shots. Details: `results/swing_check/README.md`.

## Not changed

- No shot or practice detection: `classification` is always `"unknown"`, with a reason.
