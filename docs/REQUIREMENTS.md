# Lane 1A: what GolfAI expects

Source: `GolfAI-Challenge-1-Swing-Motion-Intelligence.pdf`, pages 3, 5, 8, 9, 10. Quotes are copied from the brief.
Everything here is either a graded requirement or a stated bonus. Our own targets live in [TEST_PLAN.md](TEST_PLAN.md).

## Must-dos

| ID | Brief says | How we prove it |
|---|---|---|
| M1 | "records a range session continuously from a phone on a stand, face-on or down-the-line" (app, browser page, or anything that runs on the phone) | 30-minute run on the camera; both views in the test set |
| M2 | "Detect each swing on the phone itself as it happens, and save it as a short clip from just before address to just after finish. Throw away the gaps; only the clips leave the phone." | Detection runs on-device in airplane mode; storage shows clips only |
| M3 | "Keep the last few seconds of video in memory, so a clip never misses the start of a swing." | Every captured clip starts before the labelled address |
| M4 | "Time the 8 events of each swing, and detect the camera view and whether the golfer is right- or left-handed." | Per-event error in ms against labels; view and handedness accuracy |
| M5 | "Upload only the swing clips with their result file, and keep working when the network drops." | Airplane-mode test mid-session; every clip arrives once afterwards |
| M6 | "Run a 30-minute session on a mid-range phone without overheating, and report frames processed per second, battery used, and data uploaded compared with the full video." | Measured table on a named mid-range phone |

## Required proof (page 5)

- **P1.** "Download at least 5 long range sessions from YouTube with different golfers and views."
- **P2.** "Feed each one into your solution on a real phone at normal speed, as if it came from the camera."
- **P3.** "Mark the start and end of every swing and its 8 events by hand."
- **P4.** Measure "swings captured and missed, clips with no swing in them, timing error for clip edges and events in milliseconds, and frames per second, battery and temperature on the phone."
- **P5.** "Also report event timing on GolfDB's test clips." This is separate from the range sessions.

## Required deliverables (page 9)

- **R1.** "an installable app or a link that opens on a phone, which saves swing clips and a result file."
- **R2.** "a simple viewer that plays the video with your results drawn on top" (for 1A: swing clips and events).
- **R3.** "clear code, honesty about what doesn't work, and a setup someone else can follow."
- **R4.** Say which tools and models were used, and "show what you added" (FAQ).

## Result file (page 8)

One JSON per video or session. 1A fields, with the brief's example values:

```json
{"video": "range_session_01.mp4", "fps": 60, "duration_ms": 1812000,
 "device": {"model": "Redmi Note 13", "fps_processed": 28, "battery_used_pct": 9,
            "uploaded_mb": 41, "full_video_mb": 2150},
 "swings": [{
   "swing_id": 1, "start_ms": 12040, "end_ms": 14620, "confidence": 0.94,
   "clip": "clips/swing_001.mp4", "view": "face_on", "handedness": "right",
   "events_ms": {"address": 12310, "toe_up": 12820, "mid_backswing": 13010, "top": 13300,
                 "mid_downswing": 13460, "impact": 13560, "mid_follow_through": 13650,
                 "finish": 14400}}]}
```

Rules: times in ms from the start of the video. "Leave out a value you can't measure, rather than guess it."

Note from the example: clip padding is about 270 ms before address and 220 ms after finish. That's only an example, but it shows the tightness they have in mind.

## The 8 events (page 3, GolfDB definitions)

| # | Event | Definition |
|---|---|---|
| 1 | Address | Set up, just before the club starts moving back |
| 2 | Toe-up | Club shaft level with the ground on the way back |
| 3 | Mid-backswing | Lead arm level with the ground on the way back |
| 4 | Top | The club changes direction, from back to forward |
| 5 | Mid-downswing | Lead arm level with the ground on the way down |
| 6 | Impact | The club head hits the ball |
| 7 | Mid-follow-through | Shaft level with the ground after impact |
| 8 | Finish | Just before the golfer relaxes the final pose |

## Hard parts the brief names (page 5)

| Hard part | Requirement it implies |
|---|---|
| A small phone, a long session | "Use light models, and do heavy work only when something moves." |
| Not missing the start | "The clip has to reach back in time." |
| Gaps that look busy | Teeing up, waggling, walking past, next-bay golfers are not swings |
| Impact between frames | "Estimate the moment; don't just pick the nearest frame." |
| Fuzzy start and finish | SwingNet: 76.1% on all 8 events, 91.8% without address and finish |
| Every phone is different | Different cameras, frame rates, speeds, "held upright or sideways" |

## How it's judged (page 9)

1. "Captures every swing and trims the gaps"
2. "Precise clip and event timing"
3. "Runs smoothly on a mid-range phone for a whole session"
4. "Uploads only the clips, and copes with no network"

GolfAI also tests the best entries "on our own videos". We never see those.

## Bonuses (page 10, none required)

- **B1 Instant replay:** "show each swing on screen seconds after it happens."
- **B2 Shot or practice:** "label each swing as a shot or a practice swing, and keep both."
- **B3 Tempo:** "the time from address to top, divided by the time from top to impact."
- **B4 Android and iPhone:** "the same solution works on both."

## Rules and timeline

- Don't claim the tool "predicts, prevents or diagnoses injury" (FAQ).
- AI coding tools and existing models are allowed if disclosed.
- By submitting, you give GolfAI a free, permanent licence to your work.
- Day 1 kickoff, **day 11 curveball** ("A small change to every lane's requirements"), day 21 deadline. Submission links are still to come.
