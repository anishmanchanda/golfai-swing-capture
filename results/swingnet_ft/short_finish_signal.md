# Short-finish swings: a second signal instead of a lower threshold (15 Nov, branch `events-v6`)

**Why this matters:** GolfAI's reply (11 Nov) says a swing counts if it goes through the impact zone into the follow-through, including short, compact shots. Practice swings are captured too, labelled practice. Only movements that stop before impact don't count. Most swings the rule drops for "no second rise after impact" do go through impact, so they should count. Lowering `minFollowRise` doesn't work (`missed_swings.md`: at 0.6 it adds 7 real and 36 false).

Nothing is applied. `Settings.kt` and the swing rule are untouched. This uses the Python copy of the rule (`tools/rule_trace.py`) through `tools/follow_signal.py`.

## What separates them (measured on the port's features)

Every swing that reached impact on the 4 videos (johnnyfo29, johnnydtl29, ye40, adam22). Median [10th–90th percentile].

| Group | n | Top height above address (torso lengths) | Downswing speed (torso/s) | Downswing ms |
|---|---|---|---|---|
| Kept by the rule | 342 | 1.12 [0.77–1.66] | 7.4 [4.9–14.5] | 334 |
| Dropped, real swings (my frame labels) | 20 | **1.39 [0.97–1.56]** | 5.8 | 442 |
| Dropped, not swings (the 0.6 extras) | 33 | **0.66 [0.55–0.75]** | 16.8 (pose jumps) | 97 |

**How high the backswing went** separates them. The false ones are waggles and bends that only lift the hands about 0.66 torso lengths; the real short-finish swings reach a full top. The height after impact, which is the current test, doesn't separate them.

## The check, chosen on two videos and tested once on the other two

Proposed second path: a swing dropped for "no second rise after impact" is kept anyway if its top was at least **0.95** torso lengths above address. 0.95 was chosen on johnnyfo29 + ye40 alone, just under their lowest real swing (0.97).

| | Real swings rescued (labelled) | False rescued (labelled) | Other clips it rescues (checked below) |
|---|---|---|---|
| Fit: johnnyfo29 + ye40 | 13/13 | 0/3 | 11 |
| **Test: adam22 + johnnydtl29** | **5/7** | **1/30** | 8 |

The two real swings it misses on the test videos are adam22 swings whose backlit pose only reached 0.55 and 0.64.

## Every rescued clip I hadn't labelled, checked in the frames (inferred, my reading)

20 clips (19 unlabelled, plus the 1 labelled false). Sheets are in `data/sheets/rescue/`.

| Result | Fit videos | Test videos | Clips (video, impact s) |
|---|---|---|---|
| A shot (ball seen leaving) or a full swing through impact | 7 | 0 | johnnyfo29 1582.5; ye40 1456.5, 1516.7, 1527.5, 1544.6, 1548.9, 1613.3 |
| A practice swing through impact | 1 | 2 | ye40 824.2; johnnydtl29 730.1, 732.3 |
| Unclear (half swing, or back and down with no finish) | 2 | 1 | johnnyfo29 216.3, 462.3; johnnydtl29 133.7 |
| Not a swing (standing, walking, arm swing with no club, lowering the club from a finish) | 1 | 6 | ye40 28.3; adam22 130.9, 295.1, 474.0, 1160.6; johnnydtl29 343.2, 1580.4 |

ye40's shots between 1516 and 1614 s weren't in my missed-swing list. That confirms the 30 was a floor.

## Overall (inferred, from the labels and frame checks above)

| | Real or practice swings added | Not swings added | Unclear |
|---|---|---|---|
| Lower `minFollowRise` to 0.6 | 7 | 36 | 0 |
| **Top-height check at 0.95** | **28** (18 labelled, 8 new on fit videos, 2 new on test videos) | **7** | 3 |
| of which on the test videos | 7 | 6 | 1 |

- The test videos give the honest number: 7 real against 6 false.
- adam22, a backlit silhouette, gives 4 of those false. On johnnyfo29, ye40 and johnnydtl29 together it's 23 real against 3 false.
- Most adam22 false ones have a very fast "downswing" (12–33 torso/s), which is a pose jump, not a swing. A speed cap on this path might remove them, but I noticed it after seeing the test videos, so it isn't tested.

## Not done

- Not built into the phone rule. It would be one extra condition where the rule drops a swing for "no second rise". Those swings would get a lower confidence and a "practice/unknown" label. The change goes in `shared/` and the iPad's Swift, then the test videos are rerun.
- The labels are my reading of frames, not a person's.
