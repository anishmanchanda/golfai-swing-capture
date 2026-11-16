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

   On the phone: press **Start**, note what the status line says about upright or sideways, wait 20 seconds, press **Test clip (last 3 s)**, wait 10 seconds, press **Stop**.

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
