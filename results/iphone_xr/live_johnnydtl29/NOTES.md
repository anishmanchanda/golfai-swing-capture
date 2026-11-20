# iPhone XR, live camera, 32 minutes (20–21 Nov)

The XR stood upright on a stand, filming a Mac screen that played the whole johnnydtl29 range session (29.1 min, unedited) in QuickTime. The app ran its live camera path: camera → pose → swing rule → clips, launched with `-portrait YES` (commit 1b18461). The phone was plugged in and charging the whole time. Everything is **measured**, except where it says otherwise.

**What it isn't:** a real range. It's a screen, filmed indoors, with the phone charging. There are no battery numbers and no outdoor heat. The owner sped up the video near the end, where the golfer has left (after the last swing; the swing timings show no shift).

## Session

| | |
|---|---|
| Length | 1948 s (32.5 min), from Start to Stop |
| Camera frames | 58,383 at 30.0 fps; 1080x1920, upright |
| Swing clips | 42, 0 lost; all 42 decode (ffprobe) |
| Pose | 13.6 runs a second on average (`pose_runs` / time). About 16–18 during movement, about 10 in still stretches (the battery-saving schedule: 5 a second when nothing moves). One pose run took 29 ms at the start and 34 ms at the end |
| Heat (iOS thermal state) | nominal, **fair** from 5 min, **serious** from 23 min to the end |
| Clips against video | 217 MB of clips; the app counted 2438 MB for the whole camera video (8.9%) |
| Battery | Charging: +5%. Not a result |

## Against the same video fed as a file

The reference is the XR's own video-file run of johnnydtl29 (`results/iphone_xr/johnnydtl29`, 43 clips; the iPad found the same 43). Each file-run swing was matched to the nearest live clip after a fixed offset, because Start was pressed 23.5 s after the video began.

- **42 of 43 matched.** The offset stayed at 23.5–23.6 s for every one, so the impact times agree to within about 0.1 s.
- **The only one not matched is at 5:43 (343.3 s).** The iPad notes call it a club lift, not a swing, so the live run was right to skip it.
- **No live clip is unmatched.**
- **The first swing (0:24) came 0.5 s after Start.** It was saved, but its impact is 1.5 s later than the file run's, because the app hadn't seen the backswing.
- **The arm swing with no club at 26:20 (1580.4 s)** was saved live too. It's a false clip that both runs share (the owner spotted it as live swing 40).

So, against the file run on the same video: every swing it found was also found live, and nothing extra was saved. That's agreement between two runs of the same app, not accuracy: the reference's own 43 include 2 non-swings (club lift, arm swing), and swings that both runs miss can't show up here.

## Files

`result.json`, `swings.json`, `telemetry.csv` from the phone, and `swing_010_frames.jpg` (frames from one live clip). The clips stay in `data/camera/xr_live_johnnydtl29/`, not in git.
