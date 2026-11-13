# Held-out test: 4 new videos, 60 blind clips (14 Nov, branch `events-v6`)

The owner marked 60 random clips from johnnydtl29, johnnyfo29, ye40 and adam22 without seeing any proposal. Nothing was trained or fitted on these videos. All numbers are measured; raw output is in `out_blind_new.txt`, from `tools/score_blind_new.py`.

**Clips:** 56 marked, 3 unreadable (adam22 #25 and #31, johnnyfo29 #13), 1 not a swing (adam22 #6). That's 1 false clip in 60.

## Within 2 frames, and median error (56 swings)

| Event | SwingNet | Hybrid | v6 |
|---|---|---|---|
| Address | 14, 133 ms | 17, 125 ms | **20, 67 ms** |
| Toe-up | 36, 33 ms | 38, 33 ms | 38, 33 ms |
| Mid-backswing (53) | 32, 33 ms | 32, 33 ms | 32, 33 ms |
| Top | 24, 67 ms | same | same |
| Mid-downswing (53) | 36, 33 ms | same | same |
| Impact | 48, 17 ms | same | same |
| Mid-follow-through | 42, 17 ms | same | same |
| Finish | 7, 167 ms | same | same |

- **Address: v6's gain holds on new videos.** Against the hybrid, v6 is closer on 34 swings, tied on 9 and worse on 13. SwingNet's address runs late (median +133 ms); v6's median offset is 0.
- **Top runs late** by a median of 66 ms on all three. Nothing has been tried for it yet.
- **Finish is the weak event:** 7 of 56.

## Finish: the dropped prior, tested as it was

The finish prior removed on 13 Nov (weight 8, 480 ms after mid-follow-through, spread 128 ms) was scored with those numbers unchanged, so this is a held-out test of it.

| | within 2 frames | within 5 | median error |
|---|---|---|---|
| SwingNet's finish (v6 today) | 7/56 | 18 | 167 ms |
| With the finish prior | **25/56** | **45** | **50 ms** |
| Fixed mid-follow-through + 480 ms | 22/56 | 44 | 67 ms |

- The prior is closer on 40 swings, tied on 8 and worse on 8. The largest loss is 400 ms (johnnydtl29 #17).
- **It's still close to a fixed offset.** The plain "+480 ms" rule gets 22/56, so most of the gain is the offset, not the model.
- **The owner's finish sits a steady time after mid-follow-through:** median 500 ms, middle half 434–566 ms. The first blind round, marked at the start of the hold, had a median of 546 ms (18 swings). So changing the instruction to "end of the hold" didn't move the marks later. These golfers hold the pose briefly, or the two points are close in practice.
- SwingNet's finish is often far later: 12 of 56 are over 500 ms after the owner's mark.

## adam22 (backlit), 12 swings, reported separately

- Impact 8/12, toe-up 12/12 for SwingNet: the easy events survive.
- Address 1/12 for all three, and v6's median error (167 ms) is worse than the hybrid's (125 ms).
- Mid-backswing 0/9 and mid-downswing 2/9.
- The owner skipped mid-backswing and mid-downswing on 3 swings, and found the video hard to mark, so these marks are less sure too.

Without adam22 (44 swings): address is 13 for SwingNet, 16 for the hybrid and 19 for v6 (medians 133, 117 and 66 ms).

## Limits

- One marker, one pass. Marker error isn't measured, and at 60 fps "within 2 frames" is 33 ms.
- ye40 is 30 fps; the other three are 60 fps.
- These are iPad clips. Android clips weren't scored.

## Decision, 14 Nov

The owner chose to restore the finish prior. v6 now re-picks both address and finish, using the numbers from 13 Nov unchanged. On these 56 swings, v6 scores 20/56 on address and 25/56 on finish within 2 frames. These are the same marks that justified the change, so further held-out marks are needed to confirm it.
