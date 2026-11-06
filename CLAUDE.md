# Swing Capture (GolfAI Hack-to-Hire, Lane 1A)

A phone on a stand films a whole range session, finds each swing on the phone, saves only the swing clips with event times, and uploads only those clips. Requirements are in [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md), using IDs M1–M6, P1–P5, R1–R4 and B1–B4.

**If you were asked to run the Android tests, follow [docs/ANDROID_TESTS.md](docs/ANDROID_TESTS.md).** Current state is in [docs/MVP_STATUS.md](docs/MVP_STATUS.md).

## Layout

| Path | What it is |
|---|---|
| `shared/` | Plain Kotlin: swing rule, buffer, pose scheduling, upload queue, result file. Has the unit tests |
| `app/` | Android app, package `golfai.capture`: Camera2, MediaCodec, MediaPipe Pose Lite on the CPU |
| `ios/` | iPhone and iPad port in Swift, using Apple Vision instead of MediaPipe. Mac only |
| `tools/run_android.py` | Runs test videos through the Android app. Works on Windows |
| `tools/run_sessions.sh`, `tools/make_review.py` | iOS runner and review-video maker. Mac only |
| `tools/compare_results.py` | Compares two `result.json` files by impact time |
| `results/` | Small result files from each device, committed |
| `data/` | Videos and clips, git-ignored. Many GB. Never commit it |

## Commands

Windows PowerShell. Needs JDK 17, Android SDK platform 35 and Python 3:

```powershell
.\gradlew.bat --no-daemon :shared:test
```

```powershell
.\gradlew.bat --no-daemon :app:assembleDebug
```

## Rules

- **No claim without a measurement.** Say whether a result is measured, inferred or unverified, and report failures as they are.
- **Device agreement isn't accuracy.** Matching the iPad shows two devices agree, not that either is right.
- **Don't tune thresholds** in `shared/.../Settings.kt` to make a result look better. Report the result instead.
- **Keep video-file tests at normal speed.** Frames must arrive on the wall clock, as the camera delivers them.
- **Emulator battery, heat and speed numbers aren't results.**
- Commit only to a `results/...` branch unless the project owner asks otherwise. Don't commit clips or videos.
