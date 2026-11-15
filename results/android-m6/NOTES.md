# Android results: android-m6 (vivo V2040, heat test and upload test)

15 Nov 2026, by Keshav with Claude Code, following [docs/ANDROID_TESTS.md](../../docs/ANDROID_TESTS.md) Test 3 and Test 4. Every number is marked **(measured)** or **(inferred)**.

## Phone and code

- Phone: vivo V2040, Qualcomm SM7150, Android 13, arm64, 7.8 GB RAM (`phone.json`) (measured).
- Code: `main` at `0eb59c1` (merged curveball build, with the vivo decoder fix and upright support). No code changed, including `Settings.kt`. `:shared:test` passes 57 of 57 and the debug APK built and installed (measured).
- Before the tests I moved the phone's old upload queue aside, so `pending_uploads` would only count these tests. Nothing was deleted:
  - Before the heat test, `files/outbox` went to `files/outbox_before_m6`. It held 441 files and 660 MB left over from the earlier file runs (measured).
  - Before the upload test, the camera sessions' queue went to `files/outbox_camera_m6`, 12 files (measured).

## Test 3: heat test, phone upright, unplugged, 30 minutes

**Setup:**
- Phone upright (portrait) on a stand, unplugged, no case, facing a laptop screen.
- The screen played [ASMR Golf: Driving Range Session for a High Handicap Golfer](https://youtu.be/Wmo6Q93EH0A). Its thumbnail shows a face-on view; I didn't confirm the angle through the whole video.
- Camera mode, Start pressed on the phone. Phone at 100% battery when set up.

**Sessions on the phone (measured):** there were four. The main one is the last.

| Session | Length | Clips | View label | Note |
|---|---|---|---|---|
| `s20261115-171000` | 30 s | 0 | – | short start before the test |
| `s20261115-171339` | 120 s | 2 | down_the_line ×2 | short start before the test |
| `s20261115-171826` | 79 s | 1 | down_the_line | first try at the test; stopped and restarted at about 17:21 |
| **`s20261115-172133`** | **1952 s (32.5 min)** | **1** | **face_on** | **the heat test** |

"Ended a little early" was what was reported, but the main session's telemetry runs 1952 s, longer than 30 minutes (measured). It was stopped at about 17:54 and plugged in straight away; the pull ran at 17:54:54 (measured).

### Numbers for the main session `s20261115-172133`

| Quantity | Value | |
|---|---|---|
| Battery % at start → end | 98% → 78% (20% used in 32.5 min) | measured, `telemetry.csv` |
| Battery temperature at start | 33.9°C | measured |
| Battery temperature, peak | 43.0°C, at the end; it rose steadily: 37.3 at 5 min, 39.8 at 10, 40.9 at 15, 41.8 at 20, 42.4 at 25, 42.8 at 30 | measured |
| System battery temperature right after plugging in (`battery_after_camera.txt`) | 42.6°C at 78% | measured |
| Highest `thermal_status` | none (every row) | measured |
| Pose fps (last `pose_runs` / `elapsed_s`) | 14420 / 1952 = 7.39 | measured |
| Camera frames seen | 55982 (28.7 fps) | measured |
| Frames dropped (frames pose didn't analyse) | 30535 (55% of frames seen) | measured |
| Clips lost | 0 | measured |
| Clips | 1 | measured |
| `full_video_mb` in result.json | 2440.2 | measured |

- **Not a room-temperature start:** the phone started at 33.9°C. It had been charging and had run the three short sessions first. So the 9.1°C rise is from a warm start (measured), and the peak from a cool start is unknown.
- No one reported the phone being too hot to hold.

### Clip checks: FAILED

**Every camera clip is unreadable (measured).** That's all 4 clips across all 4 sessions:
- They decode to grey and green noise in ffmpeg 9.0.2 and in Windows Media Player (checked by eye on `s20261115-171339/clips/swing_001.mp4`).
- ffmpeg reports no decode errors. Each is h264 High, 1920×1080, `yuvj420p`, with a keyframe as the first frame.
- So I can't say whether any clip plays upright or starts before the swing.
- What I can say:
  - The short sessions' clips carry a 90° rotation tag, and Media Player shows them as portrait (measured).
  - The file-test clips made by the same app on this phone (14 and 15 Nov, and the upload test below) play correctly.
  - So the fault is in camera recording on this phone (inferred), not in clip cutting in general.
- I haven't looked into the cause. No code was changed, per the instructions.

### Upright check: probably FAILED for the main session

- **The main session's clip has no rotation tag** (rotation 0). The three short sessions' clips are tagged 90° (measured).
- So when Start was pressed for the main session, the app probably took the phone to be in landscape (inferred). For example, a stand that leans back far enough makes the app treat the phone as lying flat, and it then uses the screen's locked landscape orientation.
- That would also explain why the main session found **1 swing in 32.5 minutes** (inferred). The short sessions found 3 swings in about 3.5 minutes (measured). Pose would have seen the golfer on their side.
- The app's `sensor=… device=… rotation=…` log line for that Start was no longer in logcat when I looked, so the rotation the app chose is inferred from the clip tag, not read from the log.
- **Camera sessions don't write `landmarks.csv`**, so the "head above hips" check couldn't be done for the camera.

### swings.json (measured)

| Session | camera_view | handedness |
|---|---|---|
| `s20261115-172133` (main) | face_on ×1 | right ×1 |
| `s20261115-171339` | down_the_line ×2 | right ×2 |
| `s20261115-171826` | down_the_line ×1 | right ×1 |

- The main session says `face_on`, as expected. With only 1 swing, and the rotation probably wrong, that's weak evidence.
- The short sessions say `down_the_line`, and I can't tell from the unreadable clips which is right.

## Test 4: upload with the network down (plugged in)

**Setup:** exactly as in Test 4: `adb reverse tcp:8000 tcp:8000`, `python tools/mock_server.py --port 8000 --out data/uploads`, push lefty16 as `upload.mp4`, and start the app with session `upload1` and server `http://127.0.0.1:8000/v1/upload`. The timeline is in `upload1/timeline.txt` (measured):
- App started at 17:57:35 (t0).
- **Server stopped at t0 + 186 s** (18:00:41). A test request got no answer, so it was down.
- **Server restarted at t0 + 485 s** (18:05:40), which is a 5-minute outage.
- Session finished at t0 + 1007 s. The phone's queue was empty 1 s later.

| Quantity | Value | |
|---|---|---|
| Highest `pending_uploads` during the outage | 13, at 456 s | measured, `upload1/telemetry.csv` |
| `pending_uploads` after the restart | 3 at 487 s, 0 at 547 s; then briefly 3 when new clips queued, and 0 at the end | measured |
| Returned to 0 | yes; last row 0, and the phone's queue was empty after the session | measured |
| Clips in result.json | 42 | measured |
| Files in `data/uploads/upload1` | 44: 42 clips + result.json + swings.json | measured |
| Missing clips | 0 | measured |
| Uploaded clips identical to the phone's copies | 42 of 42, byte for byte; result.json and swings.json identical too | measured |
| Unplayable clips | 0. All 42 have a duration and decode; I viewed one by eye and it shows the golfer. `swing_036.mp4` prints one ffmpeg warning ("co located POCs unavailable"), but it decodes all 115 frames, and the phone's own copy prints the same warning | measured |
| uploaded_mb against full_video_mb (result.json device block) | **55.8 MB against 199.9 MB** (28% of the full video) | measured |

`pending_uploads` rose from 0 to 13 during the outage and returned to 0 after it, and every clip arrived, so **Test 4 passes** (measured). `battery_used_pct` is −2 because the phone was charging (measured).

## Not done / still open

- A readable camera clip, and an upright check with the rotation actually turned. Both need the camera recording fault found first, and then a repeat with Start pressed while the phone stands upright.
- A heat test from room temperature. This run started at 33.9°C.
