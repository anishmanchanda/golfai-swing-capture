# Overnight, 14 Nov (branch `events-v6`)

All of this is on `events-v6`, committed. Nothing touches `Settings.kt`, the swing rule, `swing-rule-v5` or the phone app. Each item says whether it's **measured** (a number against your blind marks), **inferred** (my reading of frames) or **unverified**.

## Counting note

Two files count "within 2 frames" differently. `out_blind_new.txt` and `held_out_summary.md` count only marks that are at most 2.00 frames away; everything written after that rounds to the nearest frame, which adds a few. v6 on your 56 new swings: address 20 → 23, toe-up 38 → 43, top 24 → 28, impact 48 → 53, finish 25 → 31. The tables below use the rounded count.

## 1. Event proposals on the Mac (v6)

- **Finish prior restored in v6 at your OK** (measured). Weight 8, tested fit-old/test-new: SwingNet's finish 11/56, v6's 31/56, median 167 → 50 ms (closer on 40, tied on 8, worse on 8). Fitting the weight on the old videos alone also picks 8.
- **Address** (measured): SwingNet 14, v6 23 of 56; median error 133 → 67 ms.
- **Top runs late** (measured): v6 28/56. Shifting it 33 ms earlier gives 31/56, a small gain, **not built in**.
- **Where v6 misses by over 5 frames** (inferred, sorted using my independent marks): top is the model being late, not your marks (7 of 12 big misses; the rest unclear). On adam22 most big address misses are v6 landing 9–20 frames before you, inside a still hold of 0.4–0.5 s where both choices are defensible. Finish misses are mostly a matter of where in the hold to mark.

## 2. My own eye-marks against yours (measured; AI marks, not ground truth)

I marked all 56 clips from frame sheets without seeing yours (50 are clean: 5 were a calibration pilot, 1 I'd seen). Within 2 frames of your marks: impact 48/50, toe-up 39, top 29, address 23, mid-swing events 26/47 and 21/47, finish 10. **I'm no better than v6 on any event except top (29 against 25), so I didn't extend the test set with more of my marks.** Saved in `labels/review/blind_new/claude_marks.json`.

## 3. Swings the iPad run didn't clip

- **At least 30 full swings with no clip, against 340 clips** (inferred, from frame strips; a floor, because my strips can miss swings). By video: johnnyfo29 10, adam22 15, ye40 5, johnnydtl29 0. So the iPad found at most about 92% of the swings in these videos.
- **Why the rule dropped them** (measured, from a Python port of the rule that reproduces the iPad's clips exactly on three videos): 21 of the first 29 reached impact and failed the rule's "hands must rise again after impact" test (`minFollowRise` 0.8; their best rises were 0.06–0.76). 7 failed timing rules, 1 unexplained.
- **A lower threshold doesn't fix it** (measured, every extra clip checked in frames): at 0.6 it adds 43 clips, of which 7 are real swings (5 with no clip before, 2 inside an existing clip) and 36 are waggles, bending or walking. Details: `missed_swings.md`.
- **False clips:** of the 60 random clips you marked, 1 was not a swing (adam22 #6) and 3 were left unmarked as unreadable or skipped (measured; a small sample).

## 4. The phone rule's own event times (measured; this is what the phone reports)

Against your 56 new marks, within 2 frames: address 4, top 42, impact 18, finish 0. Top is better than SwingNet's. Address is about 0.3 s late and finish about 1 s late, every time. Constant corrections fitted on your 18 old blind swings only improve the new ones: address −266 ms (4 → 16), impact +33 ms (18 → 35), top +34 ms (42 → 46), finish as impact + 674 ms (0 → 27, but I chose the impact anchor after seeing the results; chosen on the old videos alone it's 12). A full 8-event set from the rule's three anchors scores well on the mid-swing events (31/53 and 40/53) and top, and poorly on toe-up (24) and mid-follow-through (18). Details and caveats: `rule_event_times.md`.

## 5. Android (Keshav's upright build, `results/android-upright`, pushed ~04:15)

- **Verified** (I re-ran `compare_results.py` on his result files against `results/ipad_v4`): johnnydtl29 39 in common (2 phone-only), johnnyfo29 69 (3 phone-only, 6 iPad-only), ye40 155 (3 and 2), adam22 41 (25 and 28), lefty16 39 of 39 (1 phone-only). Those match his NOTES.md. From the landscape-only build's 0, the four portrait videos go to 304 of 340 in common. His reading of johnnyfo29 and adam22 (3 iPad-only swings with a phone clip about 1.7 s earlier; adam22 pairs 1.2–1.8 s apart) also checks out in the files.
- **The phone finds some swings the iPad rule missed** (measured): 11 of my 30 unclipped swings have a phone clip with no iPad clip beside it (adam22 9 of 15, ye40 2 of 5, johnnyfo29 0 of 10). Part of adam22's gap with the iPad is the two devices seeing different swings, not the phone missing them.
- **The phone's own event times against your marks** (measured, the 51 of your 56 marked swings that the phone also clipped), within 2 frames: address 1/51 (+317 ms), top 41/51, impact 35/51 (−42 ms), finish 0/51 (+1299 ms). Same pattern as the iPad rule's (address 3, top 41, impact 18, finish 0), with a better impact.
- **The same corrections, fitted on the old iPad videos and not refitted on the phone:** address −266 ms 1 → 12, impact +33 ms 35 → 42, finish as impact + 674 ms 0 → 27 (the anchor was chosen after seeing the iPad results). **The top correction (+34 ms) hurts on the phone: 41 → 35**, because the phone's top is already within a frame of yours.
- **Not done:** the upright camera test and the unplugged heat test (need the phone and you). Keshav's runs were plugged in, so none of the heat numbers count towards M6. Dragging a hitting area on an upright phone isn't fixed.
- Both upright code commits are reviewed by reading only; the second (`03391cd`) after his first run showed the first alone failed on 90°-rotated video.

## Decisions for you

1. **Swings with a short finish:** the rule drops full swings whose hands don't rise again after impact. A lower threshold adds far more false clips than real ones, so the choice is whether to count these as swings, and how, with GolfAI's answer on what counts.
2. **Phone event times:** whether to apply constant corrections to the reported times (address, impact, finish from impact, plus the missing events; not top, which the phone already gets right). It changes the phone's code, in the reported times and not the clip bounds. For you and Keshav.
3. **Top −33 ms in the proposals:** small gain, not built in.
4. **Merge `events-v6`:** still only proposals and tools.
5. **Address pre-roll:** unchanged, still your call.

## Not done / not verified

- The upright camera test and the unplugged heat test (they need the phone and you).
- Whether any of the 30 missed swings are practice swings (the event checklist says practice swings count; the Android notes say small rehearsals don't).
- Everything above rests on your one pass of marks; marker error isn't measured.
