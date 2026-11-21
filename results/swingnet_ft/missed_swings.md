# Swings the iPad run didn't clip: what I found by looking (14 Nov, branch `events-v6`)

Nobody has reviewed this but me. Counts come from my own reading of frame strips, so they are **inferred**, not ground truth. The reasons the rule rejected each swing are **measured**: they come from a Python port of the swing rule (`tools/rule_trace.py`) that reproduces the iPad's own clips exactly on three videos (75/75, 39/39, 157/157) and finds all 69 of adam22's plus 3 more.

## How I looked

- For each video I took the moments *outside* the iPad's clips (clip window ±1.5 s) where pose put the hands above the shoulders, plus stretches where pose was lost and the picture changed sharply. That's 250 candidates and 64 sheets of 12-frame strips, 0.3 s apart.
- **This only finds swings the pose already flagged as hands-high, or that fall in a pose gap.** A swing pose never saw hands-high would not be in my strips, so the counts below are lower bounds.

## Full swings I saw with no iPad clip (the club reached the top and a real downswing followed)

| Video | iPad clips | Full swings seen without a clip | Also seen: short, half or practice-like swings |
|---|---|---|---|
| johnnydtl29 | 39 | 0 | 2 (729.5 s, 731.9 s) |
| johnnyfo29 | 75 | **10** (201, 236, 261, 284, 310, 330, 458, 732, 1193, 1598 s) | 2 uncertain |
| ye40 | 157 | **5** (637, 1340, 1434, 1436, 1816 s) | 1 (1456 s) |
| adam22 (backlit) | 69 | **15** (12.8, 45.6, 48.4, 69.9, 82.8, 105.8, 213.6, 248.2, 458.4, 466.5, 923.2, 964.6, 1131.9, 1259.8, 1302.9 s) | about 5, hard to tell in silhouette |
| **Total** | **340** | **30** | |

That's at least 30 swings on top of the 340 clipped, about 9% more. Put the other way round: the iPad found at most about 92% of the swings in these videos (340 of at least 370). The 923.2 s one turned up late, while checking the what-if below, which tells me my strips missed some: treat 30 as a floor.

An earlier note in `docs/archive/OVERNIGHT_PROGRESS.md` listed adam22 at 69.5 s and 70.3 s as two swings; they're one. The 49.7 s one is the finish of the 48.4 s swing.

## Why the rule rejected them (measured, from the port)

| Reason | Of the first 29 found |
|---|---|
| **"No second rise after impact"**: the hands reached impact, then rose less than 0.80 torso lengths above address afterwards (`minFollowRise`). Best rises were 0.06–0.76; several were 0.63–0.76. | **21** (johnnyfo29 10, ye40 4, adam22 7) |
| Timing rules: backswing under 250 ms, downswing over 700 ms, or downswing too slow | 7 (adam22 6, ye40 1) |
| No rejection logged | 1 (adam22 105.8 s) |

So the main loss is the rehearsal filter. It's there on purpose (`docs/DETECTOR_V2.md`): a swing with no rise afterwards is treated as a rehearsal. The swings it drops here are full swings with a low or short finish.

## What-if: would a lower follow-through threshold fix it? (measured; not applied)

`Settings.kt` is untouched. The port was run with `minFollowRise` lowered, counting clips found:

| minFollowRise | johnnyfo29 | johnnydtl29 | ye40 | adam22 |
|---|---|---|---|---|
| 0.8 (now) | 75 | 39 | 157 | 72 |
| 0.7 | 77 | 40 | 157 | 83 |
| 0.6 | 79 | 41 | 158 | 105 |
| 0.5 | 79 | 43 | 159 | 129, and 3 of the iPad's 69 swings lost |

I looked at every extra clip at 0.6 in the frames (43 clips: johnnyfo29 4, johnnydtl29 2, ye40 1, adam22 36).

| Extra clips at 0.6 | Count |
|---|---|
| A real swing that had no clip | 5 (johnnyfo29 262 s, ye40 1341 s, adam22 13.6, 49.7 and 923.2 s) |
| A real second swing inside an iPad clip already (adam22 387.7 s, 420.1 s) | 2 |
| Not a swing: waggle, bending to place a ball, walking, the end of the previous swing, standing | **36** |

- **Lowering the threshold to 0.6 recovers 4 of the 29 swings I found missing, and adds 36 false clips.** Most missed swings rose only 0.06–0.5 afterwards; reaching them would take a threshold too low to be a rehearsal filter at all.
- 0.5 also loses 3 of the iPad's own 69 adam22 clips.
- **No single threshold fixes this.** Whether to count short-finish swings is a product decision, and it sits with the owner and GolfAI's answer on what counts as a swing.

## Not checked

- Whether any of the 29 are practice swings. The event checklist says practice swings count; the Android test notes say small rehearsals don't.
- Android: Keshav's upright build finds a clip near 11 of my 30 unclipped swings (adam22 9 of 15, ye40 2 of 5, johnnyfo29 0 of 10), so the phone and iPad rule miss different swings; this note itself covers the iPad's pose.
