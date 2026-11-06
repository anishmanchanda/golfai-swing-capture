# Test plan

Targets marked **ours** are self-set. The brief gives no numeric pass marks for 1A.

## 1. Rules that protect the numbers

### File harness must behave like a camera (P2)
A file can feed frames faster than real time, or wait for a slow pipeline. A camera does neither.

- Frames become available at their real timestamps.
- If the pipeline is busy, older frames are skipped and counted as dropped.
- Report dropped frames alongside every result.
- How: the app's file test releases frames on the wall clock and analysis takes only the newest frame (`acquireLatestImage`), the same path as the camera.

### Labels are made before and without the model
- Label **blind**. Never start from model output and correct it, because labels would lean towards the model.
- Write the rules below first, and don't change them after seeing results. If a rule must change, relabel and record why.

## 2. Labelling rules

| Mark | Rule |
|---|---|
| Address | Last frame before the club head starts moving back (brief: "just before the club starts moving back") |
| Top | First frame where the club has changed direction |
| Impact | Frame nearest club-ball contact |
| Finish | Last frame before the golfer visibly relaxes the final pose |
| Other events | GolfDB definitions in [REQUIREMENTS.md](REQUIREMENTS.md) |
| **True swing** | Address to finish |

A **practice swing counts as a swing**, labelled `shot: false`. A waggle does not count. If the swing is cut off or fully blocked, label it `usable: false`, and exclude it from scoring.

If an event can't be seen, leave it out rather than guessing.

Sanity check: re-label one session a few days later. That difference sets the floor for how small an error we can claim.

### Label file (`labels/<session>.json`)

```json
{"video": "session_01.mp4", "fps": 30, "duration_ms": 1812000,
 "source_url": "https://youtube.com/...", "continuous": true,
 "golfers_visible": 1, "audio": "clean",
 "swings": [{
   "swing_id": 1, "usable": true, "shot": true,
   "view": "face_on", "handedness": "right", "club": "iron",
   "golfer": "A", "lighting": "day", "others_moving": false,
   "events_ms": {"address": 12310, "top": 13300, "impact": 13560, "finish": 14400}}]}
```

The extra fields cost seconds per swing now and save relabelling after the day-11 curveball.

### Choosing sessions (P1)
- At least 5, with different golfers, and both views represented.
- **Unedited footage only.** Jump cuts look like motion and aren't a continuous session. Record `continuous`.
- Checked: brief refs 9 and 10 are both edited broadcasts of one pro, with 28 and 87 scene changes, and were used to tune the rule. Use them for development, not for the held-out test.
- Include at least one with music or no club sound, since D9 must survive that.
- Include left-handed golfers and wedge or half swings if we can find them.

**Keep two sessions as a held-out test.** Tune only on the others. Report both sets separately, because results on tuning data flatter the detector.

## 3. Tests by judging heading

### Captures every swing and trims the gaps (M2, M3)
A detected swing matches a label if their time ranges overlap, and one detection can match only one label. It only counts as **captured** if the clip contains both address and finish. A clip with part of a swing counts as **partial** and doesn't earn credit.

| Metric | Target (ours) |
|---|---|
| Swings captured / partial / missed | ≥ 95% captured on held-out sessions |
| Clips with no swing | ≤ 1 per session |
| Clips missing address | 0 |
| Share of session kept | Reported |

### Precise clip and event timing (M4, P5)
| Metric | Target (ours) |
|---|---|
| Clip start before address, clip end after finish | 100–1000 ms; report signed values and the median |
| Event error per event | Median and 90th percentile in ms |
| Impact error, at 30 and 60 fps | Below one frame interval |
| GolfDB test split, all 8 events (PCE) | Beat 71.5% (repo's own weights, verified); stretch 76.1% (paper) |
| View and handedness accuracy | ≥ 95% among swings where we report a value |

### Runs smoothly on a mid-range phone (M6)
Report for the named phone: frame rate processed, dropped frames, battery %, temperature over time, thermal status changes, peak memory. All tests in airplane mode unless testing upload.

| Check | Target (ours) |
|---|---|
| 30-minute session completes without thermal throttling of capture | Yes |
| Pipeline frame rate | Never below capture needs during a swing |
| Battery used | Reported, with the baseline run for comparison |

**Baseline first:** camera and encoder only, 30 minutes, no ML. If that overheats the phone, no detector saves it.

### Uploads only the clips, and copes with no network (M5)
| Check | Pass |
|---|---|
| Uploaded MB vs full video MB | Reported; only clips and result files sent |
| Airplane mode on for 10 minutes mid-session | Detection continues; nothing lost |
| Network returns | Every queued clip arrives exactly once |
| App killed with clips queued | Queue resumes after restart |
| Upload fails halfway | Retries without duplicates |

## 4. Automated tests in this repo

| What | Where | Proves | Doesn't prove |
|---|---|---|---|
| Swing rule on synthetic pose | `shared/src/test` | Logic: full swing, wedge, waggle, walking past, left-hander, 30/60 fps | Real-world accuracy |
| Rolling buffer | `shared/src/test` | Keyframe rule, window kept, eviction, refuses late clips | Encoder behaviour on a phone |
| View, handedness, tempo, pose scheduling, hitting-area rotation | `shared/src/test` | Logic | Real-world accuracy |
| Upload queue | `shared/src/test` | Retry, restart, replacement, against a local server | Mobile networks |
| Upload names | `tools/test_mock_server.py` | Unsafe names are refused | A real server |
| Result file | `shared/src/test` | Schema, unknown values left out | Upload |
| Metrics | `tools/test_evaluate.py` | Matching and errors are computed correctly | Label quality |

Passing these does **not** mean the app works. Only runs on a real phone can show that.

## 5. Re-test loop

```text
video ─► tools/extract_pose.py ─► landmarks.csv ─► Kotlin replay ─► result.json ─► tools/evaluate.py + labels ─► metrics
```

Pose is extracted once per session and cached, so re-running the rule over every session takes seconds. The Kotlin tested here is the same code that ships.

Limits: desktop MediaPipe may not match phone MediaPipe, and the loop runs pose on every frame while the phone runs the cascade. Final numbers must come from the phone (P2).

## 6. Before submitting

- [ ] All must-dos have measured evidence
- [ ] Held-out sessions reported separately
- [ ] Viewer works (R2)
- [ ] GolfDB report done (P5)
- [ ] A stranger can follow the README on a clean machine
- [ ] Tools, models and licences disclosed (R4)
- [ ] Failures listed honestly
