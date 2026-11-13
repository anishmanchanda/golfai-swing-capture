# How good are the phone rule's own event times? (14 Nov, branch `events-v6`)

The event times the product reports come from the pose swing rule (`SwingDetector`), not from SwingNet. SwingNet only pre-fills proposals on the Mac. Until now I'd scored SwingNet, hybrid and v6 against your blind marks, so this scores the rule itself.

**All numbers are measured** against your 56 blind marks on the 4 new videos (tests) and your 18 blind marks on the 7 old videos (fits). The rule's times are the ones in `results/ipad_v4/*/result.json`. Nothing here is applied; `Settings.kt` and the swing rule are untouched.

## The rule's times as they are

Within 2 frames of your mark, 56 new swings. v6 (Mac-only SwingNet) alongside, for reference.

| Event | Rule today | Median error, signed (+ = rule later) | v6 |
|---|---|---|---|
| Address | **4/56** | 333 ms, **+300 ms** | 23/56 |
| Top | **42/56** | 33 ms, −17 ms | 28/56 |
| Impact | 18/56 | 79 ms, **−79 ms** | 53/56 |
| Finish | **0/56** | 1052 ms, **+1052 ms** | 31/56 |

- **Top is good, better than SwingNet's.** The hands' highest point is a clean signal for it. On the 18 old swings the rule's top is 16/18 against SwingNet's 17/18, so it holds up on both sets.
- **Address is about 0.3 s late and finish is about 1 s late, every time.** The rule's address is the last low point before the hands rise, and its finish is the moment the golfer relaxes. You mark the setup and the hold.
- **Impact is early by 80 ms** on the new videos (33 ms on the old ones).

## A constant correction, fitted on the old videos only, tested on the new ones

| Event | Correction | New 56, within 2 frames | Median error |
|---|---|---|---|
| Address | −266 ms | 4 → **16** | 333 → 100 ms |
| Top | +34 ms | 42 → **46** | 33 → 34 ms |
| Impact | +33 ms | 18 → **35** | 79 → 46 ms |
| Finish | rule's impact + 674 ms | 0 → **27** | 1052 → 56 ms |

- Finish works as a distance from impact, not as an offset from the rule's own finish: the old gaps were 573–830 ms (middle half) and the new ones 646–780 ms, steady across both sets. As a fixed offset from the rule's finish it fails (0/56), because the old per-video offsets range from −0.4 to −2.1 s.
- **That makes finish about as good as v6 gets with SwingNet** (27 against 31 of 56, median 56 against 50 ms), from the rule's times alone, which the phone can already produce.
- **Where it stops helping:** address is still only 16/56. The old videos' per-video offsets run from −100 to −400 ms, so one constant is too coarse. Impact at 35/56 is well short of v6's 53/56.

## Caveats

- The corrections are fitted on only 18 swings from 7 videos; the offsets vary between videos (address −100 to −400 ms, impact −8 to +310 ms).
- These are the iPad's pose and rule. The phone's would differ in detail; Keshav's upright-build numbers on the new videos aren't pushed yet, so I haven't checked them.
- A change like this would touch the phone's code, in the event times only, not the clip bounds (the clip end uses the rule's finish plus padding). Whether to do it is a decision for the owner and Keshav; I haven't touched `shared/`.
- Your marks are one person's, one pass.
