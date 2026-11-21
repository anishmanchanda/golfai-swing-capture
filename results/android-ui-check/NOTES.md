# Android UI check on the vivo V2040 (21 Nov 2026): the app crashes on launch

By Keshav with Claude Code. Every point is **(measured)** unless marked inferred.

**Result:**
- **The new UI build crashes every time it is opened from the home screen.** No screen ever appeared.
- So none of steps 2–6 could be done: no screenshots, no gear sheet, no session, no clips.

## Setup

- `main` at `409571d`, after `git pull origin main`.
- APK: `swing-capture-ui-test.apk`, downloaded with `gh release download test-apks -p swing-capture-ui-test.apk -R anishmanchanda/golfai-swing-capture --clobber`. It is 65,603,550 bytes, SHA-256 starting `7b75e5b4e98cbdce`.
- `adb install -r -g` printed `Success` (03:12:49).
- Phone: vivo V2040, Android 13 (SDK 33). Plugged in, at 25% and 27.8°C. Upright on the stand.
- `adb logcat -c` before launch. No app or setting change.

## What happened

- **The app icon is green**, as expected (Keshav checked by eye).
- Keshav tapped the icon. The app didn't open.
- logcat has **two** `FATAL EXCEPTION: main` crashes for `golfai.capture`, at 03:13:40 and 03:13:41, one for each tap. Both have the same cause:

```
java.lang.RuntimeException: Unable to start activity ComponentInfo{golfai.capture/golfai.capture.MainActivity}:
java.lang.NullPointerException: Attempt to invoke virtual method 'android.view.WindowInsetsController
com.android.internal.policy.DecorView.getWindowInsetsController()' on a null object reference
    at com.android.internal.policy.PhoneWindow.getInsetsController(PhoneWindow.java:4084)
    at golfai.capture.MainActivity.hideSystemBars(MainActivity.kt:677)
    at golfai.capture.MainActivity.onCreate(MainActivity.kt:153)
```

The full crash lines are in `crash_logcat.txt`.

## Likely cause (inferred, from the stack trace and the source; not tested)

On branch `claude/ui-android-51d398` (`536655f`), `onCreate` runs three steps in this order:

```kotlin
window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
hideSystemBars()   // line 153: reads window.insetsController
buildUi()          // calls setContentView(layer) at line 825
```

- `hideSystemBars()` reads `window.insetsController` (line 677) before `setContentView` has run.
- At that moment the window has no decor view yet.
- On this phone's Android 13, `PhoneWindow.getInsetsController()` then throws a NullPointerException instead of returning null. So the `?.let` in the code doesn't protect against it.
- **Possible fix** (for the app owner; not made here, as instructed): call `hideSystemBars()` after `buildUi()`, or touch `window.decorView` first.

## Not done

- Every check in steps 2–6: setup hint pill, Start button, gear sheet, hitting area, phase strip, "Swing N saved" card, status bar, end-of-session card, Share, New session, the pull, and upright clips. All of them need the app to open.
- So there are no screenshots, and no `result.json` or clip count.

## Files

- `crash_logcat.txt`: the `AndroidRuntime` and `golfai` activity lines from `adb logcat -d`.
