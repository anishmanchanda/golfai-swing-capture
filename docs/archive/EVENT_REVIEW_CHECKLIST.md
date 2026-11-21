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

## Part 1: Mark 25 swings from scratch (not a review)

This part deliberately shows no generated times, so your marks can check them fairly. The 25 swings were picked at random and come up one after another.

- [ ] Open [mark_swings.html](../../tools/mark_swings.html) in Chrome.
- [ ] Under **Test swings**, choose the `data/sessions` folder once. Chrome may ask to confirm "upload", but files stay on your Mac.
- [ ] For each swing, step with `←` `→` and press `1`–`8` on the right frame. `Shift`+`1`–`8` means the event didn't happen, and `X` means there's no swing in the clip. After all 8, the next swing opens by itself.
- [ ] Press **Save JSON** at the end. Move `test_swings.labels.json` to `labels/review/events/`.

## Part 2: Review the generated times

This is the review. Each clip shows 8 frames, one per event, with the generated time under each. The proposals come from SwingNet and can be wrong. Address and finish are its weakest events. The least certain clips come first, and these are usually the ones needing the most correction. Your progress is saved in the browser, so you can stop at any time.

1. Open [review_events.html](../../tools/review_events.html) in Chrome.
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

## Part 3: Blind marking (21 swings)

This settles whether the retrained model or SwingNet places events better. Nothing is proposed, so your marks can't lean toward either model. The 21 swings are 3 from each video that no person has reviewed.

1. Open [review_events.html](../../tools/review_events.html) in Chrome.
2. Under **Run folder**, choose `data/blind`.
3. For each swing, step through the clip and mark each event on its frame. Use the definitions in the first table. **Finish is the end of the hold:** the last frame before the golfer relaxes, not the first frame of the held pose. (The first blind round, 13 Nov, was marked at the start of the hold by mistake.)

| Key | Does |
|---|---|
| `←` `→` | Step one frame (`Shift` for 5; hold to run) |
| `1`–`8` | Mark that event at the frame on screen |
| Click a small picture | Jump back to that event |
| `D` | Clear the selected event |
| `Enter` | Save and go to the next swing. Needs address, top and impact |
| `X` | No swing in this clip |
| `U` | Can't judge |

4. Press **Save JSON** at the end. Move `blind_marks.json` to `labels/review/blind/`.

If `data/blind` is missing, run `.venv/bin/python tools/make_blind_set.py`.
