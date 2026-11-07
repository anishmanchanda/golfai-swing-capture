# Event review checklist

Check the 8 event times on the iPad clips. Do Part 1 first, and do it before looking at any proposals: it's the only part that gives a fair timing number.

Times here are rough guesses: about 30 minutes for Part 1, and 10–15 seconds a clip for Part 2 (about 2 hours for all 489 clips, split however you like).

## What counts

A swing doesn't need all 8 events. It counts if the club goes back from address, changes direction, and comes forward through the ball position. This is our own definition until GolfAI answers.

- **Practice swing:** counts as a swing.
- **Waggle, placing a ball, handling the club:** no swing.
- **Event that doesn't happen:** mark it "didn't happen". A short swing may have no toe-up or mid-follow-through.
- **Not sure:** use `U`. Don't guess.

| # | Event | Mark the frame where |
|---|---|---|
| 1 | Address | The golfer is set, just before the club starts back |
| 2 | Toe-up | The shaft is level with the ground on the way back |
| 3 | Mid-backswing | The lead arm is level with the ground on the way back |
| 4 | Top | The club changes direction, from back to forward |
| 5 | Mid-downswing | The lead arm is level with the ground on the way down |
| 6 | Impact | The club head hits the ball |
| 7 | Mid-follow-through | The shaft is level with the ground after impact |
| 8 | Finish | Just before the golfer relaxes the final pose |

## Part 1: Mark 25 swings from scratch

These swings were picked at random. Don't open Part 2 for a video until its swings here are done.

1. Open [mark_swings.html](../tools/mark_swings.html) in Chrome.
2. Choose the video and set **fps** to the value in the table. A wrong fps makes every time wrong.
3. Click the video's timeline at each listed time. The swing starts within a few seconds after it.
4. Press `N`, then step with `←` `→` and mark: `S` start, `1`–`8` events, `E` end. `Shift`+`1`–`8` means the event didn't happen.
5. If there's no swing there, press nothing and go to the next time.
6. Press **Save JSON** when the video is done. Move the file to `labels/review/events/`.

| Done | Video | fps | Go to these times |
|---|---|---|---|
| [ ] | [lefty16](../data/sessions/lefty16/video.mp4) | 30 | 0:35, 3:12, 9:51, 11:31, 15:28 |
| [ ] | [pro27](../data/sessions/pro27/video.mp4) | 30 | 3:01, 9:49, 10:53, 14:20, 26:04 |
| [ ] | [hcp15](../data/sessions/hcp15/video.mp4) | 25 | 0:41, 2:23, 3:34, 5:43, 9:23 |
| [ ] | [korda24](../data/sessions/korda24/video.mp4) | 25 | 1:17, 3:24, 7:09, 7:47, 21:26 |
| [ ] | [rory40](../data/sessions/rory40/video.mp4) | 29.97 | 9:03, 9:40, 12:44, 15:10, 36:23 |

## Part 2: Accept or correct the proposals

The proposals come from SwingNet and can be wrong. Address and finish are its weakest events. The least certain clips come first, and these are usually the ones needing the most correction. Your progress is saved in the browser, so you can stop at any time.

1. Open [review_events.html](../tools/review_events.html) in Chrome.
2. Under **Run folder**, choose the video's `ipad_v4` folder from the table. Chrome may ask to confirm "upload", but files stay on your Mac.
3. For each clip, look at the 8 frames and use these keys:

| Key | Does |
|---|---|
| `Enter` | Accept and go to the next clip |
| `1`–`8` | Pick an event |
| `←` `→` | Move it one frame (`Shift` for 5) |
| `D` | The event didn't happen |
| `X` | No swing in this clip |
| `U` | Can't judge |
| `Backspace` | Previous clip |

4. Press **Save JSON** when the video is done. Move the file to `labels/review/events/`.

| Done | Folder | Clips |
|---|---|---|
| [ ] | `data/sessions/lefty16/ipad_v4` | 39 |
| [ ] | `data/sessions/ref09/ipad_v4` | 31 |
| [ ] | `data/sessions/korda24/ipad_v4` | 57 |
| [ ] | `data/sessions/hcp15/ipad_v4` | 58 |
| [ ] | `data/sessions/pro27/ipad_v4` | 77 |
| [ ] | `data/sessions/rory40/ipad_v4` | 76 |
| [ ] | `data/sessions/raw44/ipad_v4` | 151 |

## How this gets reported

- **Part 1** is the headline: marked by hand, without seeing proposals.
- **Part 2** is reported as AI-proposed and human-reviewed, not hand-marked. A reviewer tends to accept what's shown, so its errors can look smaller than they are.
- These videos also shaped the swing rule, so missed-swing and false-clip scores from them are tuning results, not a clean test.
