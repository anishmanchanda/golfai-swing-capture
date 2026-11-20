# iPhone XR, video-file runs (20 Nov)

iPhone XR (iPhone11,8, A12, iOS 18.7.1). Each video played through the app at normal speed with `tools/run_sessions.sh`, plugged into the Mac and charging the whole time. Build: main at dae82ad. Everything here is **measured**, except where it says otherwise.

| Video | Minutes | Clips | Lost | Pose fps | Heat (iOS thermal state) |
|---|---|---|---|---|---|
| johnnydtl29 | 29.1 | 43 | 0 | 9.0 | nominal, fair from 13.5 min, **serious** from 27 min |
| ye40 | 40.2 | 168 | 0 | 12.7 | nominal, fair from 10.5 min, **serious** from 20.5 min to the end |

Same videos on the other devices:

| Video | XR vs iPad Air 4 (`ipad_v5`) | XR vs vivo V2040 (`android-curveball`) |
|---|---|---|
| johnnydtl29 | 43 shared, 0 only XR, 0 only iPad; impact gap median 3 ms, max 71 | 41 shared, 2 only XR (343.3, 1580.4 s), 1 only vivo (1108.3 s); median 22 ms |
| ye40 | 167 shared, 1 only XR (638.7 s), 2 only iPad (824.2, 1246.1 s); median 0 ms, max 236 | 159 shared, 9 only XR, 16 only vivo; median 48 ms |

What this shows:

- The rule runs on a 2018 iPhone with no lost clips, at a pose rate close to the iPad's (12.7 against 13.1 fps on ye40).
- The XR and iPad agree on almost every swing. Their small differences come from different pose rates, so different frames reach the rule. Agreement between devices isn't accuracy.
- **Heat:** the XR reached iOS's "serious" state (the third of four) on both videos, and stayed there to the end of ye40. It was charging the whole time, which adds heat, so this doesn't show how it does unplugged. No clips were lost while it was serious. Pose runs a second, first 5 min against last 5 min: ye40 11.9 to 13.0 (no slowdown); johnnydtl29 11.9 to 8.9. The pose schedule also changes with what's happening in the video, so the johnnydtl29 drop can't be pinned on heat from this alone.
- Battery numbers mean nothing here: the phone was charging, and its battery is old.

Not done: the live camera on the XR.
