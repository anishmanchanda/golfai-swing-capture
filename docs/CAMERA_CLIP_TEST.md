# Camera clip test on the vivo (17 Nov)

**Why:** in the 15 Nov heat test every camera clip decoded to grey and green noise (`results/android-m6/NOTES.md`). Clips cut from video files on the same phone play fine, so the fault is in live camera recording. The recording code is the standard Camera2 → encoder path, so the cause can't be read from the code. This test records three short clips, each with a different set of camera streams, to see which one gives a real picture.

**About 10 minutes. The phone can stay plugged in.** Nothing here is a result until it has run.

## What changed in this APK (`swing-capture-camera-test.apk`)

- A `streams` option chooses what the camera feeds: `all` (encoder + pose + 1080p preview, as before), `smallpreview` (the preview at 720p), `nopreview` (encoder + pose only; the screen stays black while filming).
- Orientation: if the phone reads as lying flat when Start is pressed, the app now uses the last orientation it could tell, not the screen's locked landscape. After Start the status line says "Filming upright (portrait)." or "Filming sideways (landscape)."
- It also has SwingNet and the event-order fix, so it replaces `swing-capture-debug.apk` for the SwingNet run too.

## Steps

1. Install. It has the same signing key as the last APK, so no uninstall is needed:

```powershell
adb install -r -g swing-capture-camera-test.apk
```

2. Stand the phone upright on the stand it used for the heat test, at the same lean, pointing at something that moves (a person waving is enough).

3. Do this three times, with `all`, then `nopreview`, then `smallpreview` in place of `MODE`:

```powershell
adb shell am force-stop golfai.capture
```

```powershell
adb shell am start -n golfai.capture/.MainActivity --es streams MODE --es session camtest_MODE
```

   On the phone: press **Start**, note what the message under the status bar says about upright or sideways, wait 20 seconds, long-press the status bar at the top to save a test clip (last 3 s), wait 10 seconds, press **Stop**.

4. Save the log and pull the three sessions:

```powershell
adb logcat -d -s SwingCapture > data\camtest_logcat.txt
```

```powershell
adb pull /sdcard/Android/data/golfai.capture/files/sessions/camtest_all data\camtest\
```

   Repeat the pull for `camtest_nopreview` and `camtest_smallpreview`.

5. For each `clips/test_001.mp4`, save one frame as a picture and look at it:

```powershell
ffmpeg -y -ss 1 -i data\camtest\camtest_all\clips\test_001.mp4 -frames:v 1 data\camtest\all.png
```

## What to report

Commit to a branch named `results/android-camtest`, in `results/android-camtest/`: the three PNG frames, `camtest_logcat.txt` (only the `SwingCapture` lines), and a short `NOTES.md` with this table filled in. Also commit one of the noisy `test_001.mp4` files if any is still noise (they are a few MB); it is the only way the cause can be studied on the Mac.

| Mode | Picture or noise? | Plays upright? | Status line after Start | `camera streams=` log line |
|---|---|---|---|---|
| all | | | | |
| nopreview | | | | |
| smallpreview | | | | |

If a clip is missing, say so and paste the log lines around it. Don't change the app or any setting to get a clip.

---

# Round 2: encoder test (17 Nov evening)

**Round 1 result** (`results/android-camtest/NOTES.md`): noise in all three stream modes, so the streams aren't the cause. Pose found swings from the same camera at the same time, so the camera's frames are real. The clips' H.264 stream is well formed, but every frame is almost as large as a keyframe: the encoder is compressing noise (inferred). So the fault is between the camera and the hardware encoder, `OMX.qcom.video.encoder.avc`.

**This APK** (`swing-capture-encoder-test.apk`, same signing key, installs over the last one) adds an `encoder` option:

| `encoder` | What it tries |
|---|---|
| `default` | As before: the phone's default AVC encoder at 1080p (a control) |
| `profile` | The same encoder, with High profile and level 4.1 set explicitly |
| `c2qti` | Qualcomm's newer Codec2 encoder, `c2.qti.avc.encoder`, picked by name |
| `sw` | Android's software encoder, `c2.android.avc.encoder`. Slower, but if it gives a picture, the hardware encoder is the fault |
| `720` | The default encoder at 1280×720 |

At each start the app logs every AVC encoder on the phone (`avc encoders: …`) and the mode it used (`camera streams=all encoder_mode=… size=…`). If a named encoder isn't on the phone, the app stops with "Encoder … isn't on this phone." Report that; it's an answer too.

## Steps (about 12 minutes, plugged in is fine)

1. Install:

```powershell
adb install -r -g swing-capture-encoder-test.apk
```

2. Same stand, upright, pointing at the laptop playing a golf video, as in round 1. Clear the log:

```powershell
adb logcat -c
```

3. For each `MODE` in `default`, `profile`, `c2qti`, `sw`, `720`:

```powershell
adb shell am force-stop golfai.capture
```

```powershell
adb shell am start -n golfai.capture/.MainActivity --es encoder MODE --es session enc_MODE
```

   On the phone: **Start**, wait 20 s, long-press the status bar (test clip, last 3 s), wait 10 s, **Stop**.

4. Save the log and pull each session:

```powershell
adb logcat -d -s SwingCapture > data\enctest_logcat.txt
```

```powershell
adb pull /sdcard/Android/data/golfai.capture/files/sessions/enc_MODE data\enctest\
```

5. One frame from each test clip:

```powershell
ffmpeg -y -ss 1 -i data\enctest\enc_MODE\clips\test_001.mp4 -frames:v 1 data\enctest\MODE.png
```

## What to report

Commit to `results/android-enctest`, in `results/android-enctest/`: the five PNGs, `enctest_logcat.txt` (SwingCapture lines only) and a `NOTES.md` with this table. **Don't commit any mp4.**

| Mode | Picture or noise? | Plays upright? | `ffprobe` level | `camera streams=` log line |
|---|---|---|---|---|
| default | | | | |
| profile | | | | |
| c2qti | | | | |
| sw | | | | |
| 720 | | | | |

Get the level with:

```powershell
ffprobe -v error -show_entries stream=level -of csv=p=0 data\enctest\enc_MODE\clips\test_001.mp4
```

Also paste the `avc encoders:` line. Don't change the app or any setting to get a clip.

---

# Round 3: GPU relay (17 Nov night)

**Round 2 result** (`results/android-enctest/NOTES.md`): noise with the default encoder, with level 4.1 set, and at 720p. The Codec2 Qualcomm encoder isn't on the phone. The software encoder received 0 camera frames. So two different encoders fail at the same point: the camera writing straight into the encoder's input. The preview, which goes through a GPU texture, looks right (inferred reading).

**This APK** (`swing-capture-gl-test.apk`, same signing key) adds `--es encoder gl`: the camera writes into a GPU texture, and the app draws each frame into the encoder's input (`GlRelay.kt`). Same encoder, same 1080p, same timestamps. It logs `gl relay ready …`, `gl relay first frame`, and `gl relay frames=N` at Stop.

## Steps (about 8 minutes)

1. Install and clear the log:

```powershell
adb install -r -g swing-capture-gl-test.apk
```

```powershell
adb logcat -c
```

2. Same stand, upright, pointing at the laptop playing a golf video.

3. Run `default` first (control), then `gl`:

```powershell
adb shell am force-stop golfai.capture
```

```powershell
adb shell am start -n golfai.capture/.MainActivity --es encoder MODE --es session gl_MODE
```

   On the phone: **Start**, wait 20 s, long-press the status bar (test clip, last 3 s), wait 10 s, **Stop**.

4. **Only if `gl` gives a picture:** run `gl` once more for 3 minutes (session `gl_long`) with a golf video playing, so the app can cut swing clips. Press **Stop** at the end.

5. Save the log, pull the sessions and make one frame per test clip, as in round 2:

```powershell
adb logcat -d -s SwingCapture > data\gltest_logcat.txt
```

```powershell
adb pull /sdcard/Android/data/golfai.capture/files/sessions/gl_MODE data\gltest\
```

```powershell
ffmpeg -y -ss 1 -i data\gltest\gl_MODE\clips\test_001.mp4 -frames:v 1 data\gltest\MODE.png
```

## What to report

Commit to `results/android-gltest`, in `results/android-gltest/`: the PNGs, `gltest_logcat.txt` (SwingCapture lines only), the `telemetry.csv` and `result.json` of `gl_long` if it ran, and a `NOTES.md` with this table. **Don't commit any mp4.**

| Mode | Picture or noise? | Plays upright? | `gl relay frames=` | Swings found (gl_long) |
|---|---|---|---|---|
| default | | | – | – |
| gl | | | | |

If `gl_long` ran: frames and pose fps from its last `telemetry.csv` row, and whether its swing clips play (check two with ffmpeg as above). Don't change the app or any setting.

---

# Round 4: GPU relay, upright clips, then the 30-minute heat test (20 Nov night)

**Round 3 result** (`results/android-gltest/NOTES.md`): `gl` gives real pictures, `default` is still noise. The `gl` clips play sideways: the relay drew each frame already turned upright (with the sensor's 90° in the camera texture's matrix, so also squeezed into 1920x1080), and the clip's rotation tag turned it again.

**This APK** (`swing-capture-gl2-test.apk`, same signing key) changes one thing in `GlRelay.kt`: it draws each frame as the camera wrote it, like the direct path, so only the rotation tag turns it. Not yet checked on a phone.

## Step 1: orientation check (about 3 minutes, plugged in is fine)

Get the APK from the repo's GitHub release (needs `gh` signed in as a collaborator):

```powershell
gh release download test-apks -p swing-capture-gl2-test.apk -R anishmanchanda/golfai-swing-capture
```

```powershell
adb install -r -g swing-capture-gl2-test.apk
```

```powershell
adb logcat -c
```

```powershell
adb shell am force-stop golfai.capture
```

```powershell
adb shell am start -n golfai.capture/.MainActivity --es encoder gl --es session gl2_check
```

Same stand, upright, pointing at the laptop playing a golf video. **Start**, wait 20 s, long-press the status bar (test clip, last 3 s), wait 10 s, **Stop**. Then pull and make one frame, **with the rotation tag applied** (the plain command):

```powershell
adb pull /sdcard/Android/data/golfai.capture/files/sessions/gl2_check data\gltest\
```

```powershell
ffmpeg -y -ss 1 -i data\gltest\gl2_check\clips\test_001.mp4 -frames:v 1 data\gltest\gl2.png
```

**Pass:** `gl2.png` is a real picture, upright (portrait, 1080 wide by 1920 high), and not squeezed: the laptop screen keeps its usual shape and the golfer looks normal. Also open the clip in a normal video player and check it plays upright.

If it fails (sideways, upside down, mirrored or squeezed), stop and report with the PNG. Don't change the app.

## Step 2: 30-minute heat test, only if step 1 passes (M1 and M6)

1. Charge to at least 80%. Let the phone cool to room temperature, out of any case.
2. Same stand, upright, pointing at the laptop playing a long golf video (for example the ASMR range video), so the camera, encoder and pose all work.
3. Start it in `gl` mode:

```powershell
adb shell am force-stop golfai.capture
```

```powershell
adb shell am start -n golfai.capture/.MainActivity --es encoder gl --es session gl_heat30
```

4. **Unplug the phone**, press **Start**, and leave it for 30 full minutes. Stop early only if it's too hot to hold, and write down when.
5. Press **Stop**, plug in, then:

```powershell
adb logcat -d -s SwingCapture > data\gl_heat30_logcat.txt
```

```powershell
adb pull /sdcard/Android/data/golfai.capture/files/sessions/gl_heat30 data\gltest\
```

## What to report

Commit to `results/android-gl-heat`, in `results/android-gl-heat/`: `gl2.png`, the logcat files (SwingCapture lines only), `gl_heat30/telemetry.csv` and `gl_heat30/result.json`, one frame from each of two `gl_heat30` swing clips (plain ffmpeg command, tag applied), and a `NOTES.md` with:

- Step 1: upright or not, squeezed or not.
- Step 2: minutes run; battery start and end; temperature start and peak; highest `thermal_status`; pose fps (last `pose_runs` / `elapsed_s`); frames dropped; clips; clips lost; whether the two swing clips play upright.

**Don't commit any mp4.** Don't change the app or any setting.
