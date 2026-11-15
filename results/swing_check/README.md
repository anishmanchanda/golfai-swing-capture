# Blind check of the short-finish change (owner, 15 Nov)

The owner marked 52 clips without knowing which were which. 37 were the swings the short-finish check adds on the 4 held-out videos, and 15 were ordinary swings picked at random. The clips came from the Kotlin replay of the iPad's `ipad_v4` pose, made with `tools/make_swing_check.py`. The files here are `key.json` (which clip is which) and `swing_check_marks.json` (the owner's answers). **Measured.**

| Group | Clips | Shot | Practice swing | Not a swing | Can't tell |
|---|---|---|---|---|---|
| Short-finish (new) | 37 | 8 | 23 | 6 | 0 |
| Ordinary | 15 | 15 | 0 | 0 | 0 |

- GolfAI's 11 Nov reply counts both shots and practice swings. By that rule, **31 of the 37 short-finish clips are real swings (84%) and 6 are false**.
- By video:

  | Video | Real | False |
  |---|---|---|
  | johnnyfo29 | 13 | 0 |
  | ye40 | 9 | 1 |
  | johnnydtl29 | 4 | 1 |
  | adam22 (backlit) | 5 | 4 |

- **Most of what the change adds are practice swings: 23 of 37.** Many swings that finish short are rehearsals without a ball.
- Not a swing:
  - ye40 28.4;
  - johnnydtl29 1580.5;
  - adam22 131.0, 295.1, 474.0 and 1160.6.
- All 15 ordinary swings were shots, so this sample has no false clips among ordinary swings.
- My own reading of the frames (`results/ipad_v5/NOTES.md`) had called all 6 of these not swings. I also called johnnydtl29 343.3 not a swing, but the owner marked it a practice swing. Several swings I called "real shots" were marked practice swings: I can't reliably see the ball at 480p.

## What it means

- The change is worth keeping: it adds about 5 real swings for each false one.
- adam22's silhouette is the weak spot: 4 of its 9 additions are false.
- `classification` stays `"unknown"`. The rule can't tell shots from practice swings, and this check shows that matters: most short-finish swings are practice swings.
