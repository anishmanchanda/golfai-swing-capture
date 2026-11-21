# Plan

**Now:** the iOS port has run 6 sessions on an iPad ([status](../MVP_STATUS.md)). Next: the iPhone run, the review by eye, and [Android tests](../ANDROID_TESTS.md) on a friend's phone.

## Timeline (Android first)

Days count from kickoff. The kickoff email sets the dates.

| Days | Focus | Done when |
|---|---|---|
| 1–2 | Rolling-buffer spike, 30-minute heat baseline, 720p60 vs 1080p30, choose and start labelling sessions | A clip saved on a real phone includes the seconds before the trigger, and baseline numbers exist |
| 2–5 | Swing rule tuned on cached pose from real sessions, sound-onset spike, SwingNet conversion spike | Captured, missed and false clips measured |
| 5–10 | Full Android app: harness, buffer, detector, clips, result file, upload queue, basic event timing | A YouTube session played on the phone gives the same swings as the laptop loop |
| **11–13** | **Curveball: re-plan on day 11, keep these days free** | New requirement met and re-tested |
| 13–16 | Event timing polish, 30-minute tests on the mid-range phone, offline tests | Every table in the test plan is filled |
| 16–18 | Viewer, GolfDB report, tempo, replay | R2 and P5 done; B1 and B3 done |
| 18–20 | iOS port, **only if everything above is done** | Parity test passes, or it's cut |
| 20–21 | Report, README, honest failure list | Checklist in the test plan is complete |

## Rules

- Must-dos come before bonuses. iOS is the first thing to cut.
- Hardest and most likely to fail goes first.
- No claim without a measurement. Label anything that's unverified.
- If the day 1–2 buffer spike fails, use the chunks-on-disk fallback.

## What changed during planning

| Earlier idea | Now | Why |
|---|---|---|
| Challenge 3, then 2B | **1A** | User's decision: effort-driven, no gated data |
| iOS first | **Android first** | "mid-range phone" is the must-do |
| Kotlin Multiplatform on day 1 | Plain Kotlin module, multiplatform around day 18 | Toolchain setup shouldn't compete with the riskiest spike |
| Python and Kotlin detectors | Kotlin only, on cached pose | Two copies drift apart |
| Pose wakes on motion | Pose always runs, at low rate when still | The rule must see the still address |
| Motion check only uses the hitting area | Pose uses it too | Pose locked onto the caddie on ref 9 |
| Trim clips by re-encoding | Cut at keyframes and report exact times | Saves battery |
| "Hands above shoulders" | Rise relative to address height | Catches wedges and half swings |
| Viewer missing from timeline | Back in, days 16–18 | It's a required deliverable |
| iOS last, around day 18 | **iPhone 15 testing now (6 Nov), alongside Android** | User's decision after the Samsung A51 reached only 3.9 pose fps. The iPhone doesn't prove M6, so a mid-range Android run is still owed |
| MediaPipe on both | Apple Vision on iOS, for now | Needs no download; 40 of MediaPipe's 49 swings matched on ref 10. Bonus B4's "same solution" claim needs disclosing this |
| Hand labels from scratch | Check the app's clips and leftovers by eye first | User's decision to save time. Gives captured, missed and false counts, not timing, and isn't blind, so disclose it |
| CameraX | Camera2 in the spike | Needs no extra dependency, and direct encoder control is the thing being tested |

## Risks

| Risk | Likelihood | Impact | Response |
|---|---|---|---|
| No mid-range Android to test on | Unknown | **High** | Borrow one before day 2 |
| Baseline overheats the phone | Medium | High | Lower resolution or frame rate; the numbers decide |
| Buffer spike fails on the device | Low–medium | High | Chunks on disk |
| False clips from next-bay motion | Medium | Medium | Golfer area, then a classifier |
| Next-bay sounds confuse impact | Medium | Medium | Only accept sound within a detected downswing |
| SwingNet won't convert | Medium | Medium | Pose rules plus disclosed off-phone timing |
| Too few unedited YouTube sessions | Medium | Medium | Search early; film someone at a range if needed |
| Labelling takes longer than planned | High | Medium | Start day 1; split across the team |
| Curveball is bigger than "small" | Low | Medium | Days 11–13 held free; cut iOS |

## Environment, checked on this Mac

| Tool | State |
|---|---|
| JDK | Default is 25. **JDK 17 exists at `/opt/homebrew/opt/openjdk@17`; run Gradle with `JAVA_HOME` set to it** |
| Gradle | 8.11.1 in the local Gradle cache; Android Gradle Plugin 8.7.3 and Kotlin 2.1.0 cached |
| Android SDK | `~/Library/Android/sdk`, platform 35, build-tools 35. `adb` isn't on PATH. Android Studio isn't installed |
| Phone | **None connected.** A test emulator, `golfai_test`, exists |
| Python | 3.14 with `.venv` holding MediaPipe 1.2.2 and `yt-dlp`. Both work |
| Downloaded | Pose model, brief refs 9 and 10 (in `data/`, not committed) |

## Open decisions (user)

1. Which mid-range Android phone? This blocks days 1–2.
2. Team size?
3. iPhone and $99 Apple Developer account? Decide around day 17.
4. Which 5+ YouTube sessions? Refs 9 and 10 are edited broadcasts and were used for tuning, so they can't be the held-out test.
