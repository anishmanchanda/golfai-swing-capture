# Demo video script (about 4½ minutes)

The form asks for four parts in this order: the solution, a live demonstration, the evidence, and what makes the project stand out. The 44-second segment on Drive (`golfAI/demo/swing-capture-demo-segment.mp4`) already covers most of parts 1, 3 and 4, so the video is that segment cut into three pieces with your live recording in the middle. The spoken lines below are written to be read out as they are, but say them in your own words if that feels more natural. One take per part is fine; join them afterwards. A plain, clear recording is better than a polished one.

## Before you record

Give yourself about ten minutes to set up.

On the Mac, open `samples/johnnydtl29.mp4` in QuickTime, move it to 0:00, make it full screen and turn the brightness up. Close every other window and turn on Do Not Disturb, so no notification appears in the recording.

Put the iPhone XR on its stand, upright, facing the Mac screen. Open Swing Capture from the home screen, and check in settings that sound is on, so the tick is heard when a swing is saved. Start the phone's own screen recording from Control Center; it gives a much cleaner picture than filming the phone with another camera.

Everything in the demonstration happens on the phone, so the Mac only plays the range video. If you want your voice recorded by the Mac rather than the phone, start the Mac's screen recording with ⌘⇧5 and turn the microphone on; otherwise turn on the microphone in the phone's screen recording (long-press the record button in Control Center).

## Part 1: the solution (about 40 seconds)

**On screen:** the first 18 seconds of the segment. It opens with 29 minutes of range video rushing past while 42 swings land on a timeline, then shows the five steps of how the app works, then one real swing with its 8 events lighting up in turn.

**Say:**

> We're team Notfound, and this is Swing Capture, our entry for Lane 1A.
>
> A golfer at the range might film a whole session, thirty or forty minutes of video, but only the swings matter. Scrubbing through all of that to find them is painful, and uploading the whole video is slow and expensive.
>
> Swing Capture runs on a phone standing on a tripod. It watches the golfer's body with pose detection on the phone itself, recognises each swing as it happens, and saves just that swing as a short clip, together with the timing of all eight events from address to finish. Only those clips are uploaded. The same swing rule runs on Android and on iPhone.

## Part 2: the live demonstration (about 2 minutes)

This is the most important part of the video, so take your time with it.

**Opening line.** Before touching the phone, look at the camera (or just speak over the setup) and say where this runs and what the viewer is about to see.

> Before the live demo: we've run Swing Capture on four devices, two Android phones, a vivo and a Samsung Galaxy S21 FE, and two Apple devices, an iPhone XR from 2018 and an iPad Air. Today it's on the iPhone XR. Since we can't bring a golfer indoors, the phone is filming a laptop screen that plays a real range session. That's a harder picture than a real camera gets: it's a recording of a recording, with screen glare and less detail. So what you see here is closer to a worst case than to a real range.

If anyone asks how much the screen costs: on the clearer video the live run caught every real swing; on a lower-quality one it saved every full swing the app found when given the video directly, and only missed a few short, unsure ones.

**Setup.** Show the camera screen before you press Start. The pill at the top first says "Looking for the golfer…" and then turns green with "Ready" once the golfer is fully in frame. Drag a box over the golfer to mark the hitting area.

> Before a session starts, the app checks that the golfer is fully in frame, and I can mark the area where they're standing, so nobody walking past in the background gets mistaken for a swing.

**Recording.** Press Start, then play the video on the Mac and let two or three swings happen. While they do, point out the status bar at the top with the session time, the number of swings, the battery and the heat dot. Point out the strip at the bottom that lights up through address, backswing, top, downswing and finish as the golfer swings, and the card that slides up saying the swing was saved, with its tempo, a tick and an instant replay in the corner.

> Here the phone is filming a screen that plays a real range session, so that we can show it indoors. You can see it following the swing as it happens. The moment a swing finishes, the clip is saved, and the golfer gets an instant replay without touching the phone.

**Stopping.** Press Stop and let the session card appear, showing the number of swings, the duration, the average tempo, the battery used, the heat and how much of the video was kept.

> When the golfer is done, they get a summary of the session. The phone keeps only the swing clips, a small fraction of the whole video. Those clips are what would go to GolfAI: the Android app has an upload queue that sends only the clips to a server and waits out network drops. We tested it with a stand-in server on a laptop, since we don't have GolfAI's own.

If the card shows peak heat as Serious, say:

> The heat reads "serious" because this is a 2018 iPhone whose battery is down to 79% of its original capacity. Even so, in our 30-minute unplugged run it reached that level and the pose detection didn't slow down at all, and no clips were lost.

**The sessions screen.** Tap New session, then swipe up from the bottom of the screen (or tap the Sessions pill) to open the sessions page. Open the 32-minute session from the live run, which is already on the XR. Show the grid of swings, each with a still frame at impact, and scroll to the bottom for a moment to show the Unsure section, where the app puts the few swings it isn't sure about. Then open one of the swings at the top. Tap through the eight events and let the clip jump to each exact frame. Then play it at a quarter speed and let the events light up one after another, step forward a frame or two, and swipe left to move on to the next swing.

> Every swing from every session stays on the phone with all eight of its events. If I tap Top, I'm on the exact frame where the club reaches the top, and the time next to each event tells me how far it is from impact. I can slow the swing down, step through it frame by frame, and move straight on to the next one.

**Reviewing a swing on the phone.** Still on the same swing, tap Star and Keep under the video. Then swipe up to open the coach page; the small line under the controls says "Swipe up for coach tools". Pick the angle tool and tap three points, for example the shoulder, the hip and the knee, with the corner second, so the angle appears in degrees. Pick the shaft-line tool and drag along the club, starting from the hands. Press play and let the drawings stay on top of the swing as it moves. Finally, tap Sequence poster to show the eight positions of the swing side by side as a single image, and open the share sheet to show it can be saved or sent.

> A golfer or a coach can review the swing right here. I can measure an angle, draw the shaft line, and the drawings stay on while the swing plays. I can keep the swings worth keeping, star the best ones, and turn any swing into a sequence of its eight positions to save or send to a coach.

Go back to the session to show the stars and ticks on the swing cards, and tap Starred to filter down to the starred swings.

If you have a few seconds spare, show one entry of `swings.json` in the outputs folder and say: "And everything comes out in GolfAI's own swing manifest format."

## Part 3: the evidence (about 1 minute)

**On screen:** seconds 18 to 32 of the segment, with the six evidence cards and the limits line at the bottom. You can also show `docs/MVP_STATUS.md` if you want the full table.

**Say:**

> Every number we're showing has been measured on real devices, and our test phones are deliberately ordinary ones.
>
> On a mid-range vivo from around 2020, we played five full range sessions through the app, two and a third hours in total. It saved 422 swing clips and lost none. A second Android phone, a Samsung Galaxy S21 FE, did the same five sessions with the same result, and on one of them it found exactly the same 87 swings as the vivo.
>
> With the live camera, a 2018 iPhone XR filmed a 32-minute session and saved 42 clips without losing any. It caught every real swing that the app found when it was given the same video directly. Unplugged for half an hour, the XR used 15 percent of its battery, and the vivo used 22 percent and reached 44.6 degrees without ever slowing itself down.
>
> We tested uploading with a stand-in server on a laptop, since we don't have GolfAI's own. We switched it off for five minutes in the middle of a session; all 42 clips still arrived intact once it came back, and the app sent only about a quarter of the video's size.
>
> For the timing of the eight events, on GolfDB's test clips, 48.6 percent land within GolfDB's tolerance using our swing rule alone, and 73.6 percent with the optional SwingNet model running on the phone.
>
> There are limits we want to be clear about. All of our live runs filmed a screen indoors, not a real range in sunlight, and address and finish are the events we time least well.

If someone asks why Android detects pose fewer times a second than the iPhone, the answer is: "On Android, pose detection runs on the phone's main processor, while the iPhone uses Apple's dedicated AI chip, and all our test phones are older or mid-range models. It didn't cost the Android phones any swings."

## Part 4: what makes it stand out (about 30 seconds)

**On screen:** seconds 32 to 44 of the segment, ending on the card with the app icon, "Swing Capture" and "Team Notfound".

**Say:**

> What makes Swing Capture different is that everything happens on the phone. It keeps only the swings, never a two-gigabyte video, so only the swings would ever need uploading. It never cuts a swing short, because every clip starts at least three quarters of a second before address. It works on Android and on iPhone, even a 2018 iPhone, with the same rule finding the same swings. And every number we've shown you was measured, and wherever something didn't work, we've said so.

## Things to avoid

Don't call the screen recording "a real range"; it's a screen playing a real range session, and the video should say so. Don't claim that the app tells shots from practice swings, or accuracy beyond the GolfDB numbers. The iPhone app doesn't upload, because uploading was built and tested on Android, so don't say it does. And if the arm swing without a club shows up as a saved clip, don't present it as a success; it's a known false clip, and it's fine to say so.
