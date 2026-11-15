# Address and finish from stillness in the video (15 Nov): no gain

**Idea:** place address at the last still frame before toe-up, and finish at the start or end of the first still stretch after mid-follow-through, using frame-to-frame change in the 160 px golfer crop. [`tools/motion_events.py`](../../tools/motion_events.py). **Measured** against the owner's blind marks; the middle six events are v6's.

Within 2 frames of the owner's mark. The threshold is a multiple of the clip's own still level.

| | Address, old 18 | Address, new 56 | Finish, old 18 | Finish, new 56 |
|---|---|---|---|---|
| v6 (timing prior) | **12** | 20 | **10** | **25** |
| Motion, threshold 1.2, start of hold | 9 | 21 | 5 | 20 |
| Motion, threshold 1.5, start of hold | 9 | 15 | 7 | 16 |
| Motion, threshold 2, start of hold | 2 | 13 | 4 | 19 |
| Motion, end of hold (best threshold) | — | — | 4 | 13 |

- **A plain stillness threshold doesn't beat v6's prior** on either event. The best case is a tie on address (21 against 20 of 56).
- The result swings a lot with the threshold, which means whole-crop motion is too blunt: it sees the background and other people as well as the golfer.
- "End of the hold" is much worse than "start of the hold" (13 against 20 of 56), because the clip often ends, or the golfer sways, before the hold really ends.
- Not taken further on these marks. Not scored on GolfDB.
