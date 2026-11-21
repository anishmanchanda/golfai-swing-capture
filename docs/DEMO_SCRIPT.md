# Demo video script (3–5 min)

The form asks for: 1 the solution, 2 a live demonstration, 3 evidence, 4 the USP, in that order. Talk over it in your own words; the lines below are a guide, not something to read out. One take per part is fine, joined afterwards. A simple recording beats a polished one.

## Before you record (10 min)

- **Mac:** QuickTime with `samples/johnnydtl29.mp4` at 0:00, full screen, brightness up. Close every other window, turn on Do Not Disturb.
- **Phone:** the XR (or iPad) on its stand, upright, facing the Mac screen. Open Swing Capture from the home screen (the new UI turns with the phone). Sound on in settings, so the tick is heard.
- **Screen recording of the phone:** Control Center → Screen Recording on the phone itself, or film the phone with a second phone. The phone's own recording looks cleanest.
- **Review page:** `tools/review.html` open in Chrome, with `data/camera/xr_live_johnnydtl29/` ready to load (the swings.json and clips from the 32-minute live run).
- **Mac screen recording:** ⌘⇧5 → Record entire screen, with the microphone on.

## Part 1: the solution (about 40 s)

**Show:** the first part of the 44 s segment (`golfAI/demo/` on Drive: hook and "how it works"), or the phone on its stand next to the Mac.

**Say:**
- "We're team Notfound, Lane 1A, swing capture."
- "The problem: a golfer films a whole range session, maybe 30 or 40 minutes, but only the swings matter. Scrubbing through that is painful, and uploading all of it is slow and expensive."
- "Our app runs on a phone on a stand. It watches the golfer's body with pose detection on the phone itself, finds each swing as it happens, saves only that swing as a short clip with all 8 event times, and uploads only the clips."
- "It runs on Android and iPhone with the same swing rule."

## Part 2: live demonstration (about 2 min), the most important part

**Show, in order:**
1. **Setup screen (10 s):** the camera preview, the top pill saying "Looking for the golfer…" then "Ready". Drag a hitting area over the golfer on screen.
   - *Say:* "Before starting, it checks the golfer is fully in frame. I can mark where they stand."
2. **Press Start, then play the video on the Mac (45 s):** let 2–3 swings happen.
   - *Point out:* the status bar (time, swings, battery, heat dot), the phase strip lighting up Address → Backswing → Top → Downswing → Finish, the "Swing N saved" card with tempo, the tick, and the instant replay in the corner.
   - *Say:* "Here it's filming a screen playing a real range session, so we can show it indoors. It follows the swing live, and the moment a swing finishes it saves the clip and shows me an instant replay."
3. **Press Stop (10 s):** the end card with swings, duration, average tempo, battery, heat and clip size.
   - *Say:* "At the end, a session summary. Only these clips leave the phone, not the whole video."
4. **Sessions screen on the phone (30 s):** tap New session, then swipe up from the bottom (or tap the Sessions pill).
   - The list of sessions: open the 32-minute one (on the XR it's already there from the live run).
   - The swing grid with a still at impact for each swing; open one.
   - Tap through the 8 events: Address, Toe-up, Mid-back, Top, Mid-down, Impact, Follow, Finish. Each jumps to its exact frame and shows its time from impact. Play at 0.25× and watch the events light up in turn; step a frame or two.
   - ⌄ to the next swing.
   - *Say:* "Every swing is on the phone with all 8 events. Tap one and you're on that frame."
5. **Review page (20 s):** the same session in a browser.
   - Draw a shaft line or an angle on one swing (it stays on while playing), then show the sequence poster.
   - *Say:* "A coach can open the same session in any browser, draw on it, and export a sequence poster."
6. **Optional, 5 s:** one line of `swings.json` in the outputs folder. "And it all comes out in GolfAI's swing manifest format."

## Part 3: evidence (about 1 min)

**Show:** the evidence part of the segment (re-rendered with the new numbers), or `docs/MVP_STATUS.md` / the results notes on screen.

**Say only what's measured:**
- "Live camera on an iPhone XR from 2018: 32 minutes of a real range session, 42 clips, none lost. Compared with feeding the same video to the app directly, it caught every real swing."
- "Unplugged for 29 minutes it used about 15% battery, with an old battery."
- "On Android, a mid-range vivo from around 2020: 5 range sessions, 2.3 hours, 422 clips, none lost. With the network cut for 5 minutes, all 42 clips still arrived intact, and it uploaded about a quarter of the video's size."
- "A second Android phone, a Samsung Galaxy S21 FE: the same 5 sessions, 422 clips, none lost, and on one session exactly the same 87 swings as the vivo."
- "Live camera on the vivo, unplugged for 30 minutes: 22% battery, 44.6 °C, no throttling, no clips lost."
- *If asked why Android is slower:* "Pose runs on the CPU on Android and on Apple's AI chip on iPhone, and all our test phones are old or mid-range. It didn't cost Android swings."
- "For the 8 event times, on GolfDB's test clips: 48.6% within GolfDB's tolerance for the shipped rule, and 73.6% with the optional on-device SwingNet model."
- **Say the honest limits:** "The vivo's camera needed a fix, a GPU relay; it now records cleanly. Everything live was filmed off a screen indoors, not in sun at a real range, and address and finish are our weakest events."

## Part 4: USP, finish with this (about 30 s)

**Say:**
- "What makes it different: everything happens on the phone. Only the swings leave it, not a 2 GB video."
- "It never cuts off a swing: every clip starts at least 750 ms before address."
- "It works on Android and iPhone, down to a 2018 iPhone, with the same rule giving the same swings."
- "And every number we've shown is measured; where something failed, we've said so."

**End on** the segment's end card (Swing Capture, Team Notfound).

## Don'ts

- Don't call filming a screen "a real range"; say it's a screen playing a real session.
- Don't claim shot or practice detection, accuracy beyond the GolfDB numbers, or upload on iPhone (the iPhone app doesn't upload; upload was tested on Android).
- Don't show the arm-swing false clip as a success. If it comes up, say it's a known false clip.
