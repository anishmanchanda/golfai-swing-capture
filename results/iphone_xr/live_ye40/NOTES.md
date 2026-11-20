# iPhone XR, live camera, ye40, 43 minutes (21 Nov)

The XR upright on a stand, filming a Mac screen playing the whole ye40 session (40.2 min, face-on, indoor bay) in QuickTime, **plugged in**. App launched with `-portrait YES` (commit 1b18461). The video is softer than johnnydtl29 and filming a screen softens it again. Everything is **measured**, except where it says otherwise.

## Session

| | |
|---|---|
| Length | 2608 s (43.5 min) |
| Swing clips | 161, 0 lost |
| Pose | 15.4 runs a second on average; one run took 36 ms at the start, 30 ms at the end |
| Heat (iOS thermal state) | fair from 2.5 min, **serious** from 5 min to the end. It started warm, straight after the unplugged run |
| Battery | charging, not a result |

## Against the same video fed as a file

The reference is the XR's video-file run of ye40 (`results/iphone_xr/ye40`, 168 clips). Matched at a fixed offset (4.9 s), within ±1 s.

- **159 of 168 matched,** impact times a median 48 ms apart (−193 to +161 ms).
- **2 more were caught slightly outside the 1 s window:** 10:38.7 (live clip 42, 1.2 s off) and 23:18.6 (live clip 94, 1.6 s off). These are the same swings with a less certain impact time.
- **7 file-run clips weren't saved live:**
  - **6 are "short finish" clips** with low confidence (0.42–0.46), at 23:54.7, 24:16.6, 25:16.7, 25:44.6, 25:48.9 and 26:53.3. On other videos most short-finish clips turned out to be practice swings. These six weren't checked by eye (unverified). The vivo's file run didn't save four of them either.
  - **1 is a full clip at 30:55.2 (file run's swing 132).** Its frames show the golfer bending to tee up a ball and walking away, **not a swing**, so the live run was right to skip it.
- **No live clip is unmatched.**

So, against the file run on the same video: every full swing was captured live, with nothing extra. The differences are short-finish clips (mostly practice swings elsewhere, unverified here) and one non-swing. That's agreement between two runs of the same app, not accuracy.
