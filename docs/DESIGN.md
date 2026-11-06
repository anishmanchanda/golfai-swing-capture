# Design decisions

For what has actually been run, see [MVP_STATUS.md](MVP_STATUS.md).

Labels: **verified** = checked in the brief, a source, or by running it. **Recalled** = from memory, must be confirmed. **Inferred** = our reasoning, not yet tested.

Each decision lists what we rejected and what would change our mind.

## Pipeline

```text
camera or paced file ─► encoder ─► rolling buffer ─────────────┐
        │                                                      ▼
        └─► small copy ─► motion check ─► pose ─► swing rule ─► clip writer ─► event timing ─► result file ─► upload queue
```

Each stage has one input and one output and can be tested alone. All thresholds live in one settings object.

## Decisions

### D1. Android first, iOS as a bonus
- **Why:** M6 requires a mid-range phone, and the brief's example device is a Redmi Note 13 (verified). iPhone is bonus B4.
- **Rejected:** iOS first. iPhone numbers wouldn't answer M6, and iOS exposes coarser battery and thermal readings (recalled).
- **Would change if:** GolfAI confirms a mid-range iPhone is acceptable for M6.

### D2. Native app, not a web page
- **Why:** graded on battery, heat and frame rate, and native gives direct encoder access (inferred).
- **Rejected:** browser page (hotter, screen rules, encoder support varies). React Native and Flutter, because the buffer needs native code on each platform anyway (recalled).

### D3. Shared logic is plain Kotlin with no Android imports
- **Why:** it runs in fast laptop tests and can move to Kotlin Multiplatform for iOS around day 18.
- **Rejected:** setting up Kotlin Multiplatform on day 1. That spends setup time on a bonus.
- **Rejected:** a Python copy of the detector. Two copies drift apart.

### D4. Rolling buffer of encoded video in memory
| Option | Verdict |
|---|---|
| Raw frames | Rejected: 1080p is 3.1 MB per frame, about 470 MB for 5 s at 30 fps (computed) |
| Record everything, trim later | Rejected: about 2 GB per session, and against "throw away the gaps" |
| 2-second chunks on disk | **Fallback** if the spike fails |
| Encoded samples in memory | **Chosen:** about 10 MB for 5 s at typical bitrates (inferred; measure it) |

A clip can only start on a keyframe, so the buffer always keeps a window that starts on one. The window is 9 s (`Settings.bufferMs`): detection only completes once the golfer relaxes, and the swing's start must still be held by then, with an allowance for phone delay. `Settings` refuses a shorter window, and the buffer refuses a clip whose start has already gone rather than returning it late.

### D5. Don't re-encode clips
- **Why:** re-encoding costs battery and earns nothing.
- **Consequence:** the clip file starts at a keyframe, up to one keyframe interval earlier than ideal. `start_ms` reports the file's true first frame.
- **Open:** the brief's example pads by about 270 ms. Compare a 1 s and a 0.5 s keyframe interval: shorter means tighter clips but more bytes.

### D6. Three-stage detection
1. Motion check on a small image, restricted to the golfer's area.
2. Low-rate pose (about 5 fps) while nothing moves, **including when the golfer stands still**.
3. Full-rate pose and the swing rule from the moment the hands move.

Pose must not sleep through address: the rule needs to see the still hands, so pose that wakes only at the takeaway misses every swing (there's a test for this). The laptop loop runs pose on every frame, so it can't reveal a mistake here. Only phone runs can.

- **Why:** the brief warns that full pose on every frame "drains the battery and heats the phone" (verified).
- **Would change if:** next-bay motion keeps waking the expensive stage.

### D7. Swing rule: hands rise relative to address, then come down fast
- **Measured:** it now holds from 25 down to about 8 pose fps on ref 10, because a downswing is only about 240 ms and one frame can jump straight past impact. Speed is measured over 200 ms, since real pose jitter is 4–8 px a frame.
- **Why:** explainable, no training needed, runs on day 1.
- **Rejected:** "hands above shoulders", which misses half swings and wedge shots.
- **Rejected:** running SwingNet continuously, which expects trimmed clips (verified, GolfDB README).
- **Would change if:** real sessions show too many false or missed clips. Then train a small classifier on pose sequences.

### D8. Pose model: MediaPipe Pose Lite
- **Why:** built for phones (verified, brief ref 4) and has Android and iOS SDKs (recalled).
- **Rejected:** GolfPose models (ViTPose-Huge, HRNet-w48), too heavy for a phone (verified sizes in the repo; inferred for phones).
- **Rejected:** Apple Vision, which would give different results across platforms.
- **Hitting area (verified on ref 9):** pose locks onto larger people in frame, such as a caddie. A crop to the hitting area raised usable pose from 7% to 90% of frames.
- **Analysis size:** 960x540. At 640x360, a distant golfer was lost. Check the cost on a phone.

### D9. Impact: sound first, pose as fallback
- **Why:** a sound onset can place impact between frames, and silence suggests a practice swing (B2) (inferred).
- **Risk:** next-bay impacts. Only accept a sound inside a downswing the pose stage already found.
- **Risk:** audio and video are offset differently per phone, so a one-off calibration is needed (inferred).
- **Fallback:** interpolate the moment the hands cross address height. **This is what's built first.**

### D10. Other events: SwingNet on the finished clip, with pose rules for address and finish
- **Why:** MobileNetV2 based (verified); address and finish are its weak spots (verified, brief).
- **Risk:** its LSTM may not convert cleanly to TFLite (recalled, untested). Spike in week 1.
- **Fallback:** time events off-phone. The brief requires *detection* on the phone. Disclose it if we do this.
- **Licence:** GolfDB is CC BY-NC (verified). Disclose this, since GolfAI gets a licence to our work.

### D11. View and handedness from pose geometry
Shoulders wide apart suggests face-on; overlapped suggests down-the-line. Backswing direction gives handedness (inferred). Report it only when confident; otherwise leave it out.

### D12. Timestamps, never frame counts
Phones vary their frame rate. Every duration comes from frame timestamps.

### D13. App stays in the foreground with a dimmed screen
**Built:** the session ends with a message if the app leaves the screen, rather than silently recording nothing.

iOS stops the camera in the background (recalled). Doing the same on Android keeps both versions alike.

### D14. Adapt to heat
Watch the phone's thermal status and lower the pose rate as it warms. Log every change for M6. **Not built yet:** thermal status is logged but nothing acts on it.

### D15. Upload queue that survives restarts
Files wait on disk and are retried every 5 s by a plain thread, while the app is open. WorkManager (recalled) isn't used: the app already stays in the foreground, so add it only if uploads need to continue after the app closes. A repeat upload overwrites, so retries can't duplicate.

### D16. Live-camera behaviour in the file harness
File playback must release frames by timestamp, and skip frames when the pipeline is behind. Otherwise every graded number is too good. See [TEST_PLAN.md](TEST_PLAN.md).

### D17. Curveball readiness
Settings in one place, independent stages, a re-test loop that takes minutes, labels richer than today's needs, and a result format that only adds fields.

### D18. One timebase (open)
The detector sees analysis frames and the clip comes from encoder timestamps, but the result file wants one "ms from the start of the video". Define zero as the first encoded frame. Both streams should use the camera sensor clock (recalled). `CaptureSession.timeMs` removes any gap over 2 s seen on the first frame. Confirm on a phone.

### D19. Phone orientation (open)
The brief says "held upright or sideways", and the rule assumes up in the image is up in the world. Built: rotation comes from the sensor and display, is applied to pose and the hitting area, and is written into each clip. The app still locks landscape, so upright phones aren't supported yet. On the emulator a camera clip looked sideways although the computed rotation was 0, likely because the virtual camera renders as if the device were portrait. **Confirm on a real phone.**

## Spikes that settle unverified claims

| Spike | Settles | When |
|---|---|---|
| Encoded rolling buffer on the real phone | D4, D5 | Days 1–2 |
| Camera and encoder only, 30 minutes, no ML | Whether M6 is possible at all | Day 2 |
| 720p60 vs 1080p30 | Pixel load is about the same (55M vs 62M pixels/s, computed), but 60 fps doubles time resolution | Day 2 |
| Sound-onset impact on range footage | D9 | Days 2–5 |
| SwingNet to TFLite | D10 | Week 1 |
| Analysis and encoder timestamps agree | D18 | First phone run |
| Clip and pose orientation | D19 | First phone run |
| Three camera streams at once are accepted | CameraSource | First phone run |
