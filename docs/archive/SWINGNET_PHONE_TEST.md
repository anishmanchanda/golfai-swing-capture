# SwingNet on the phone: one test run (experimental)

**Goal:** find out what it costs to run SwingNet on each saved clip on the vivo, and whether it slows down live swing detection. Nothing here is a result yet.

**What changed (branch `results/swingnet-phone`):** after each clip is saved, the app decodes it, runs SwingNet on every frame, and adds an `x_swingnet` block to that swing in `swings.json` with its 8 event times and how long it took. The `events` block is still the rule's. A normal build doesn't include SwingNet at all.

## Steps

1. **Install the APK you were sent** (`swing-capture-debug.apk`, 66 MB). Don't build it yourself: the two SwingNet model files aren't in git, so your build would leave SwingNet out.

```powershell
adb install -r -g swing-capture-debug.apk
```

2. **Run one video, `ye40`,** exactly as before, phone upright and unplugged:

```powershell
python tools/run_android.py run android-swingnet ye40
```

3. **Check it was on.** This should print `SwingNet: on`:

```powershell
adb logcat -d -s SwingCapture | Select-String "SwingNet:"
```

4. **Commit `results/android-swingnet/`** on a branch named `results/android-swingnet` and push it. Also upload the clips as you did for the earlier runs.

## What to report

- Whether the run finished. After the video ends the app keeps working through any SwingNet backlog, for up to 15 minutes. If the runner says the session stalled during that wait, say so and pull the results anyway.
- The phone's temperature at the end, and whether it felt hotter than the earlier `ye40` run.
- Anything that crashed, with the `adb logcat -d -s SwingCapture` output.

## What gets compared afterwards (on the Mac)

- Pose runs per second and swings found, against the earlier `ye40` run in `results/android-curveball/ye40/`. A drop means SwingNet is taking time from live detection.
- Per clip: decode, image-layer and sequence-layer times from `x_swingnet`.
- The phone's `x_swingnet` event times against the Mac's v6 on the same uploaded clips. The phone's crop and colour conversion haven't been checked against the Mac's yet; this is that check.

SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb).
