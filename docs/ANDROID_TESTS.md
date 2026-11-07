# Android phone tests

**Goal:** find out whether the app works on this Android phone: how fast pose runs, whether it finds the same swings as the iPad, and whether it gets too hot in 30 minutes of filming. It's the first test on a phone that might count as mid-range, which requirement M6 asks for.

**Use branch `swing-rule-v5`.** The swing rule changed on 7 Nov (see [DETECTOR_V2.md](DETECTOR_V2.md)), and the iPad results to compare with are in `results/ipad_v4/`. If you have local fixes, such as decoder or speed changes for your phone, commit them on a branch made from `swing-rule-v5` before building, and list them in your notes.

```powershell
git fetch origin
```

```powershell
git switch swing-rule-v5
```

Only a Samsung A51 has been tried so far. It reached 3.9 pose fps and found 3 of the 6 swings the laptop found in the same 4 minutes, so a low pose rate here is a real possibility, not a surprise.

Time needed: about 1 hour of setup and download, then up to 3 hours of video running by itself, plus a 30-minute camera test and about 1 hour 40 minutes of watching review videos. Phone storage: at least 2 GB free. PC storage: about 10 GB. No emulator is needed.

## Setup on Windows

Install what's missing: Git, JDK 17, Python 3, and the Android command-line tools with `platform-tools`, `platforms;android-35` and `build-tools;35.0.0`.

Then, from the repo folder in PowerShell, with `<you>` as your Windows user name:

```powershell
$env:JAVA_HOME = "C:\Program Files\Eclipse Adoptium\jdk-17"   # wherever JDK 17 is
```

```powershell
Set-Content local.properties "sdk.dir=C\:\\Users\\<you>\\AppData\\Local\\Android\\Sdk"
```

```powershell
python -m pip install yt-dlp
```

On the phone: turn on Developer options and USB debugging, connect it, and allow the prompt. It must be arm64 and Android 10 or newer. If Windows can't see it, it may need the manufacturer's USB driver.

```powershell
adb devices
```

## Test 0: Build and install

```powershell
.\gradlew.bat --no-daemon :shared:test
```

```powershell
.\gradlew.bat --no-daemon :app:assembleDebug
```

```powershell
adb install -r -g app\build\outputs\apk\debug\app-debug.apk
```

**Pass:** tests pass and the app opens. Pick a label for this phone in the form `android-<model>`, such as `android-a55`, and use it below.

## Test 1: Camera buffer check (2 minutes)

Hold the phone sideways with the charging port on the right. In **Swing Capture**, press **Start**, wait 10 seconds, wave at the camera, press **Test clip** about a second later, then press **Stop**.

```powershell
python tools/run_android.py pull <label>
```

**Pass:** `data/camera/<label>/s.../clips/test_001.mp4` shows the wave and plays the right way up.

## Test 2: Video runs

Download the videos, about 2.7 GB:

```powershell
python tools/run_android.py fetch
```

Start with the shortest, 16.7 minutes. Plug the phone in, set the screen not to sleep, and leave it alone. Switching apps can stop a run.

```powershell
python tools/run_android.py run <label> lefty16
```

Then work out the pose rate from `results/<label>/lefty16/telemetry.csv`: last row's `pose_runs` divided by `elapsed_s`.

- **At least 5 pose fps:** carry on with the rest.
- **Below 5:** stop and report. Results at that rate aren't worth hours of running. Below 10 means detection may suffer, so note it either way.

```powershell
python tools/run_android.py run <label>
```

A rerun skips finished videos. An unfinished video is printed as `INCOMPLETE`, and running again retries it. The script stops by itself if the battery reaches 45°C or the phone reports critical heat.

Compare with the iPad, video by video:

```powershell
python tools/compare_results.py results/ipad_v4/lefty16/result.json results/<label>/lefty16/result.json
```

Repeat for `pro27`, `hcp15`, `korda24`, `rory40` and `raw44`. The iPad found 39, 77, 58, 57, 76 and 151 clips. This compares devices only. Plugged-in heat and battery numbers here don't count towards M6.

## Test 3: 30-minute heat test (M6)

This is the test the phone is really needed for. It must be **unplugged**.

1. Charge to at least 80%, and start with the phone at room temperature, out of direct sun and any case.
2. Put it on a stand filming a screen playing golf swing videos, so the camera, encoder and pose all work.
3. Unplug it, press **Start**, and leave it for 30 full minutes. Stop early if it feels too hot to hold comfortably, and record when and why.
4. Press **Stop**, plug in straight away, and run:

```powershell
python tools/run_android.py pull <label>
```

**Report:** battery start and end, temperature start and peak, the highest `thermal_status`, frames dropped, and clips lost, all from `telemetry.csv`.

The app's temperature column may lag: on the A51 it read 29.1°C while the system read up to 30.1°C. `battery_after_camera.txt` holds the system's reading right after you plug in, so compare the two.

Filming a screen tests heat and speed, not swing accuracy.

## Test 4: Upload with no network (optional, untested this way)

Do this only if there's time. It uses a USB tunnel, so airplane mode wouldn't cut the connection, and stopping the server stands in for the outage.

```powershell
adb reverse tcp:8000 tcp:8000
```

```powershell
python tools/mock_server.py --port 8000 --out data/uploads
```

```powershell
adb push data\sessions\lefty16\video.mp4 /sdcard/Android/data/golfai.capture/files/upload.mp4
```

```powershell
adb shell am start -S -n golfai.capture/.MainActivity --es video /sdcard/Android/data/golfai.capture/files/upload.mp4 --es session upload1 --es server http://127.0.0.1:8000/v1/upload
```

Stop the server after 3 minutes and restart it 5 minutes later.

**Pass:** `pending_uploads` in `telemetry.csv` rises during the outage and returns to 0, and `data/uploads` has one playable file per clip.

## Test 5: Review by eye

This shows whether this phone's clips are real swings and which swings it missed, which the runner can't tell you. Do it for each finished video, starting with `lefty16`. It takes about 1 hour 40 minutes across all 6 videos with leftovers at 2x, and you can split it up.

Install what it needs:

```powershell
python -m pip install opencv-python numpy
```

```powershell
winget install Gyan.FFmpeg
```

Make the two videos, using the label from the night run:

```powershell
python tools/make_review.py lefty16 <label>
```

They appear in `data/sessions/lefty16/<label>/review/`. The clip number and original video time are printed at the top of every frame.

| File | Question | What to note |
|---|---|---|
| `clips.mp4` | Does each clip contain a swing? | `clip 7: no swing`, or `clip 12: cut off` |
| `leftovers.mp4` | Is there any swing the app missed? Watch at 2x | `03:39: missed swing` |

- **Practice swing:** counts as a swing.
- **Waggle or small rehearsal:** doesn't count. A clip with only that is `no swing`.
- **Cut off:** the clip misses the start of the swing or the finish.
- **Not sure:** say `unsure`. Don't guess.

Check it yourself; Claude can't watch video for you here. Save your notes as `results/<label>/<video>/review.txt`. If nothing's wrong, write `all fine`.

```text
clip 7: no swing
clip 12: cut off
03:39: missed swing
```

This gives swings captured, swings missed and false clips. It can't measure timing error, and it isn't blind labelling, because you're checking the app's own output.

## Send the results back

Write `results/<label>/NOTES.md` with what you saw, including anything that failed. Then:

```powershell
git checkout -b results/<label>
```

```powershell
git add results/<label>
```

```powershell
git commit -m "Android results: <label>"
```

```powershell
git push -u origin results/<label>
```

Clips stay in `data/` and out of git. Keep them until the owner confirms whether they need them, because they'd have to be sent another way. Remove the app afterwards if you like:

```powershell
adb uninstall golfai.capture
```
