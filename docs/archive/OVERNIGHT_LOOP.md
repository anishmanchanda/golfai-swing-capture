# Overnight loop (10–11 Nov)

The owner is asleep. They've authorised you to work on your own until morning: use the browser pane (Colab is signed in, at https://colab.research.google.com/drive/1x2bV9Ee8G_tf3vhXUyOz_kFBb2al5XAX), the Drive folder `~/Library/CloudStorage/GoogleDrive-anishmanchanda2006@gmail.com/My Drive/golfAI/colab/`, and commit and push to `swing-rule-v5`.

At the start of each iteration, read `docs/archive/OVERNIGHT_PROGRESS.md`, which you keep up to date. Do the next unfinished step, write down what you measured, then schedule the next wakeup. Stop the loop once every step is done or blocked.

## Hard rules (these override any wish to look good)
- **The Mac has 8 GB RAM and about 12 GB of free disk.**
  - Run training, feature extraction and anything over 2 GB of RAM on Colab, not locally.
  - Short local jobs are fine, such as `swingnet_propose.py` on one video at a time, frame strips, or small scripts.
  - Before any local job longer than 5 minutes, check `vm_stat`.
- **Human labels are sacred.**
  - Never edit `labels/review/events/*.reviewed.json`.
  - Your own reviews go to `labels/review/events/<video>.ai_reviewed.json`, with `"method": "AI-reviewed (Claude), not human"`.
  - Every score you report is measured against the human labels only.
  - AI labels may be used for **training** only. When a video is the test video, its AI labels are left out too.
- **No claim without a measurement.** Write measured, inferred or unverified next to every number.
  - A change counts as better only if it improves the "events you moved" row, or the fair test on human labels.
  - Don't tune training settings over and over against the test videos. If you change a setting after seeing results, say so.
- **Don't touch `shared/.../Settings.kt` thresholds.** Commit nothing from `data/`, no clips and no videos. Don't delete anything outside `data/swingnet/cache/`.
- **Colab sessions disconnect.** If one does, reconnect and rerun the notebook. Feature caches on Drive make reruns cheap. If Colab can't give you a GPU, run on CPU or wait, and record that.
- Before the first long step, call `request_keep_awake`.

## Steps, in order
1. **Read the current Colab result** (`colab/cv_result.txt`).
   - Check the baseline line. The six middle events should match the original proposals at nearly 100%. If they don't, find out why before trusting anything else.
   - Record the table in `docs/archive/OVERNIGHT_PROGRESS.md`. `colab/data/swingnet/swingnet_ft.pth` is the model trained on everything.
2. **Fix the finish regression first.** Step 1 is done; its results are in OVERNIGHT_PROGRESS.md. The tuned model doubled the moved events, but finish fell from 101/106 to 53/106 and top from 104 to 96.
   - Look at frame strips of the tuned model's misses to find the cause. Candidates:
     - Finish sits near the clip end, in a short last 64-frame chunk (experiment 5a may fix this).
     - Too few training steps, or too many.
     - Finish labels marked as didn't happen.
   - Make one principled fix and test it once.
   - If finish still regresses, use the tuned model only for the events where it wins (address, toe-up, mid-backswing), and keep SwingNet for the rest. Say that this split was chosen after seeing the results.
   - Then use the better model for proposals:
   - Add `--model` to `tools/swingnet_propose.py` to load the fine-tuned LSTM weights.
   - If the tuned model beat SwingNet on the moved events, re-propose all 7 videos with it into `swingnet_ft.json`, beside `swingnet.json`. Don't overwrite `swingnet.json`.
   - Measure the clip-score cut-offs again on the tuned model (drop below 0.1, flag 0.1–0.2). Pick the cut-offs from the leave-one-video-out scores, not from the training scores.
3. **AI-review the clips you haven't labelled yet**: about 330 pending and 25 unsure, across the 7 videos.
   - For each clip, look at the 160 px SwingNet crops. Use a 10-frame overview strip, then ±5 frames around each proposed event.
   - Decide `accepted` (a real swing), `practice` (a practice swing with no ball), `no_swing`, or `unsure`.
   - Fix each event to the right frame using the GolfDB definitions:
     - **Address:** the frame before the backswing movement begins. On a slow takeaway, that's the first rise in movement.
     - **Toe-up and mid-follow-through:** shaft parallel to the ground.
     - **Mid-backswing and mid-downswing:** lead arm parallel to the ground.
     - **Top**, **impact** and **finish**.
     - An event can be marked as didn't happen, but address, top and impact are required for `accepted`.
   - Work through them in batches, about 15 clips per frame-strip image. Save after every batch so a crash loses little.
   - Spot-check yourself: review 10 clips that the owner already accepted *without looking at their labels*. Report your agreement within ±2 frames for each event, so the owner knows how far to trust your labels.
4. **Retrain with more data.** Train on the human labels plus your AI labels, and test leave-one-video-out on the human labels only. Compare against step 1. Keep this only if the moved-events row and the per-event rows don't get worse.
5. **Two experiments on Colab, one at a time.** Report each against step 1's numbers.
   - a) Run each clip through the LSTM in one pass, instead of 64-frame chunks. This applies to both inference and training.
   - b) Also unfreeze the last 2–3 MobileNetV2 blocks. These need the crops on Drive, not cached features. Use a lower learning rate for the CNN.
6. **Write up and commit.**
   - Update `docs/MVP_STATUS.md` (Open work) and `docs/archive/OVERNIGHT_PROGRESS.md` with a short morning summary at the top. Give the result first, then what failed, then what needs the owner.
   - Commit the tools, the docs and the label JSONs, both human and AI, to `swing-rule-v5`, and push.
   - Put the morning summary in a file and send it with SendUserFile.

## Second round (restarted 10 Nov, owner awake)
The owner restarted the loop after steps 1–6. Wake every 20 minutes at most while a Colab job runs, and don't stop just because this list is done: pick the next idea from the freedom section. Stop only when the owner says so, or when three ideas in a row fail to beat step 1.

Colab route: pack the tools, labels and `data/swingnet/cache/feat_*.npz` for the human-labelled clips into 19 MB pieces, `colab upload` them into `/content/up`, and poll the log every 60 s to keep the session alive. The script is `go.sh` in the session scratchpad. Nothing heavy on the Mac.

7. **Average instead of a hand-picked split** (`cv-seeds`). Three tuned seeds averaged, plus the mean of the tuned and SwingNet probabilities. It beats step 1 only if "moved" is above 41/82 or "all" is above 771/834 without the other falling.
8. **Finish as a held pose.** Score finish as correct when the pick falls inside the hold, measured from pose motion, and report it beside the ±2-frame score. This changes the test, not the model, so say so.
9. **Pose plus image.** Add the pose landmarks for each frame as extra LSTM inputs next to the 1280 image features.
10. **Blind labels.** When `labels/review/blind/blind_marks.json` appears, score SwingNet and the tuned model (leave-one-video-out) against it. This is the test that settles which model is better. The owner marks it with `tools/review_events.html` on `data/blind`.

## Freedom to try new ideas
The owner said: "i dont mind if you want to try something new you have the freedom as long as the results improve".

So once the steps above are done or blocked, or sooner if an idea looks clearly stronger, you may try other approaches. Examples:
- a different or bigger event model
- better crops
- combining pose with the image model
- a rule for address from motion
- extra training data under a licence that allows it

The same hard rules apply:
- **Improve means measured.** It's leave-one-video-out on the human labels, with the "moved" row as the fair test, compared against the numbers in OVERNIGHT_PROGRESS.md.
- **One idea at a time.** Record each idea in the progress file, including the ones that fail.
- **Licences:** note each new model's or dataset's licence.
- **Nothing to install system-wide.** Install into a venv or on Colab only.

## Not tonight
Don't port the event model to the phone, change the licence, change the swing rule, or touch iOS or Android code. Those need the owner.

## Third round (13 Nov, 17:30–19:30, owner away)
The owner asked me to improve both finish and address in 2 hours, on a branch (`events-v6`) so `swing-rule-v5` stays as the known-good version. Heavy runs go on Colab; the Mac only decodes saved probabilities. **Deadline: 19:30.** Leave 20 minutes for the write-up.

**Baseline is the hybrid** on the owner's 18 blind swings: 120/144 within 2 frames, address median 74 ms, finish median 126 ms.

**What I measured before choosing (blind marks, SwingNet's stored picks; I've seen these per-clip errors):**
- Address: SwingNet is late on 13 of 18, usually by 2–7 frames.
- Finish: SwingNet is late on 11 of 18, with big misses of +14, +22 and +30 frames (relaxed pose, club coming back).
- Two blind addresses sit at frame 0 (hcp15 #20, pro27 #26), so the true address may be before the clip. No decoder can fix them.

**Steps:**
11. One Colab run (`dump`): per-frame probabilities from SwingNet and the tuned model for all human-labelled and blind clips, each from a model that never saw that clip's video. Saved to `data/swingnet/probs.npz`.
12. Decode held poses at the **start of the plateau**, not the peak. Finish is the earliest frame after mid-follow-through whose finish probability reaches a fraction of its peak. Address is the earliest frame before toe-up whose address probability reaches a fraction of its peak. The fractions are set leave-one-video-out: on the blind marks, fit on 6 videos and score the 7th. Optionally, the human-moved events of the other videos are also used. Never pick a value from all 18.
13. Only if 12 fails: a data-derived cap on finish − mid-follow-through, labelled as such.
14. Only if both fail: pose-based hold detection.

**Decision rule (written before scoring):** a variant replaces the hybrid only if it is closer to the blind mark more often than the hybrid on address and finish together, and its median ms isn't worse on either. Gains of 1–2 events out of 18 are reported as noise.

Not this round: changing clip pre-roll (frame-0 addresses), `Settings.kt`, the swing rule, phone code.
