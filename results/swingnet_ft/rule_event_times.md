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
| Finish | rule's impact + 674 ms (see the note below: the anchor was chosen after seeing these results) | 0 → 27 | 1052 → 56 ms |

- Finish works much better as a distance from impact than as an offset from the rule's own finish: the old gaps were 573–830 ms (middle half) and the new ones 646–780 ms, steady across both sets. As a fixed offset from the rule's finish it fails (0/56), because the old per-video offsets range from −0.4 to −2.1 s.
- **A flattering step, said plainly:** I tried two anchors for finish (impact and top) and kept impact after seeing it scored better on the new videos (27 against 19 of 56). So 27/56 is a little optimistic. Chosen on the old videos alone (the anchor with the tightest spread), the rule picks the address and scores **12/56** (see the table below).
- **Where it stops helping:** address is still only 16/56. The old videos' per-video offsets run from −100 to −400 ms, so one constant is too coarse. Impact at 35/56 is well short of v6's 53/56.

## All 8 events from the rule's three anchors, chosen only on the old videos (`tools/rule_offsets.py`)

For each event, the anchor (address, top or impact) with the tightest spread on the 18 old swings, and the median distance to it. Scored once on the 56 new swings.

| Event | Anchor and distance | New 56, within 2 frames | Median error | Rule's own time | v6 (SwingNet) |
|---|---|---|---|---|---|
| Address | top − 900 ms | 7 | 166 ms | 4 | 23 |
| (address, if anchored to its own rule time − 266 ms) | | 16 | 100 ms | | |
| Toe-up | address + 167 ms | 24 | 67 ms | not reported | 43 |
| Mid-backswing | top − 240 ms | 31/53 | 43 ms | 12/19 | 36/53 |
| Top | top + 34 ms | 46 | 34 ms | 42 | 28 |
| Mid-downswing | impact − 66 ms | 40/53 | 37 ms | 13/18 | 39/53 |
| Impact | impact + 33 ms | 35 | 46 ms | 18 | 53 |
| Mid-follow-through | impact + 114 ms | 18 | 90 ms | not reported | 49 |
| Finish | address + 1568 ms | 12 | 176 ms | 0 | 31 |

- This gives the phone a **full set of 8 event times**, 4 of which it doesn't report today, with no SwingNet.
- **It's best where the event sits right next to its anchor:** the two mid-swing events (31/53 and 40/53, against v6's 36/53 and 39/53 on the same swings) and top (46, against v6's 28). Impact (35 against v6's 53) is behind v6.
- **It's weakest where the distance depends on the golfer's tempo:** address from the top fits tightly on the old videos (spread 91 ms) but scores only 7/56 on the new ones, so it isn't stable between golfers. Finish from the address is similar (12/56).
- Toe-up (24 against v6's 43) and mid-follow-through (18 against 49) are clearly worse than v6: nothing in the rule sits close to them.
- Counts for address are therefore 16 (own time −266 ms) or 7 (from the top). I'd quote the first, but I picked it after seeing both on the new videos, so treat 16 as the better of two.

## Caveats

- The corrections are fitted on only 18 swings from 7 videos; the offsets vary between videos (address −100 to −400 ms, impact −8 to +310 ms). Where the anchor picked on the old videos doesn't carry over to the new ones (address from the top, finish from the address), the table says so.
- These are the iPad's pose and rule. The phone's would differ in detail; Keshav's upright-build numbers on the new videos aren't pushed yet, so I haven't checked them.
- A change like this would touch the phone's code, in the event times only, not the clip bounds (the clip end uses the rule's finish plus padding). Whether to do it is a decision for the owner and Keshav; I haven't touched `shared/`.
- Your marks are one person's, one pass.
