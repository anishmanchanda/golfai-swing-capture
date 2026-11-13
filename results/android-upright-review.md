# Review: `android-upright` (14 Nov, by Anish's Claude)

Reviewed `origin/android-upright` against `events-v6`: `MainActivity.kt`, plus `FileSource.kt` (the vivo decoder fix, already known). This was a code reading only; nothing was run on a phone.

**Verdict: no blocking problems. Go ahead with the run.**

## Checked

- **Scope.** Only those two files changed. `shared/`, `Settings.kt` and the swing rule are untouched.
- **File analysis size (`videoShape`).** It's right to use the *stored* shape, not the displayed one. The decoder hands over frames as stored, and the rotation tag turns pose upright later. That's the same arrangement as the camera, where the sensor buffer is landscape and the rotation is applied.
  - My earlier request to "swap width and height for a 90/270 tag" was wrong. Your version is the correct one.
  - 1080×1920 gives 540×960. 608×1080 gives 540×960 (540.4 rounded down to an even number). 1920×1080 gives 960×540. A stored 1920×1080 with a 90 tag gives 960×540 with rotation 90.
  - `--es analysis` still overrides it, and missing metadata falls back to 960×540 with rotation 0.
- **Camera orientation (`deviceOrientation`).** It matches `OrientationEventListener`: the same axes, the same `atan2(-Y, X)`, and the same too-flat test (`4·(x²+y²) < z²`). Mapping device clockwise *d* to display rotation as `(360 − d) % 360` is right (device 90 ↔ `ROTATION_270`).
  - For a phone held landscape, gravity gives the same value the locked display did, so landscape behaviour shouldn't change. That's inferred; lefty16 and a landscape camera check will confirm it.
  - It falls back to the display value when there's no reading or the phone lies flat.
- **Clips.** The rotation reaches `CaptureSession`, which writes the orientation hint, so clips from upright sources should play upright. To be checked on the phone.

## Non-blocking (note in NOTES.md, don't fix now)

1. Orientation is read once, at Start. Turning the phone mid-session isn't handled.
2. The hitting area dragged on a landscape-locked preview won't line up on an upright phone, as you noted. The default full frame is fine.
3. The rotation-tag test cuts (90 and −90) are the right way to prove the file path. Log the `video WxH rotation=… analysis=…` line for each.

## What decides it (measured on the phone)

- The 4 upright videos, with no `--es analysis`: swings in common with `results/ipad_v4` should rise from about 0 (johnnydtl29 0/39, johnnyfo29 0/75 on the landscape-only build) to close to the iPad's counts.
- lefty16: about 39 clips, as on 8 Nov.
- The upright camera test: landmarks show head above hips, and clips play upright.

## Second commit, `03391cd` (reviewed 14 Nov, code reading only)

**Verdict: no blocking problems.** Only `PoseAnalyzer.kt` changed.

- **The turn is right for all three angles.** 90 maps (x, y) to (H − y, x), 270 maps to (y, W − x), 180 maps to (W − x, H − y), and the output size swaps for quarter turns. These are clockwise turns, as the `rotation` field means.
- **Landmark mapping needs no change.** `toFrame` already used the upright width and height for quarter turns, which is the space the turned bitmap is in.
- **The reused bitmap is safe.** Each draw covers the whole bitmap with opaque pixels, so nothing is left from the last frame.
- **Rotation 0 takes the old path**, so landscape shouldn't change. That's inferred; lefty16 confirms it.
- **Cost:** one extra bitmap draw per pose frame on upright sources. The measured pose speed on the upright videos (about 6.3 fps in Keshav's report) is the number to compare with landscape runs.
