# iPhone XR, live camera, 29.6 minutes UNPLUGGED (21 Nov)

Same setup as [live_johnnydtl29](../live_johnnydtl29/NOTES.md): the XR upright on a stand, filming a Mac screen playing the whole johnnydtl29 range session in QuickTime, app launched with `-portrait YES` (commit 1b18461). This time **on battery**, after cooling. Everything is **measured**, except where it says otherwise.

To give the 2018 phone its best run: airplane mode on, other apps closed, Low Power Mode off, screen dimmed (owner's choice). iOS reports the battery's maximum capacity as 79% (iOS's own estimate). The iPhone app has no upload, so none happened. It's a screen indoors, not a real range.

## Session

| | |
|---|---|
| Length | 1777 s (29.6 min) |
| Battery | **95% → 80%** (iOS reports in 5% steps, so 15% ± 5). On a new battery that's about 12% (15 × 0.79, using Apple's capacity figure) |
| Heat (iOS thermal state) | nominal, **fair** from 3.5 min, **serious** from 25.5 min to the end |
| Pose | 13.7 runs a second on average; one run took 38 ms at the start, 34 ms at the end |
| Camera frames | 53,278 at 30.0 fps, 1080x1920 upright |
| Swing clips | 43, 0 lost; all decode (ffprobe) |
| SwingNet | ran on all 43 clips on the phone |
| Clips against video | 231 MB of clips; the app counted 2223 MB for the whole camera video (10.4%) |

## Against the same video fed as a file

**Not used for swing counts.** During this run the owner was using the Mac: a window covered the video for a while and the video was seeked forward. The swing comparison below is kept for the record, but the swing-count result is the plugged-in run's. The battery, heat and pose numbers above are unaffected and stand.

The reference is the XR's video-file run (43 clips; the iPad found the same 43). Start was pressed 16.5 s before the video began.

- **40 of 43 matched at a fixed offset,** impact times within −125 to +31 ms of it.
- **The last 2 (28:27 and 28:44)** were saved too, as live clips 42 and 43, but 28.5 s early. The frames show real swings, because the owner seeked the video forward by about 28.5 s while the golfer was away (owner's account; the timings agree). Counted as captured.
- **The only swing not captured: 5:43 (343.3 s),** the club lift that isn't a swing. Same as the plugged-in run.
- **1 extra clip: live swing 8 at 2:13.7,** flagged short finish. Its frames show a short half swing just before the full swing at 2:18. The file run didn't save it.

So, against the file run on the same video: every real swing captured, plus one half swing. That's agreement between two runs of the same app, not accuracy (see the note in the plugged-in run).

## Against the plugged-in run

| | Plugged in (20 Nov) | Unplugged (21 Nov) |
|---|---|---|
| Swing clips, lost | 42, 0 | 43, 0 |
| Pose runs a second | 13.6 | 13.7 |
| Thermal state reaches "serious" | 23 min | 25.5 min |
| Battery | charging | 95% → 80% |
