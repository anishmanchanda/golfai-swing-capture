# Event timing: the approaches we considered (16 Nov)

GolfAI asked for a short, evidence-based note on which models or approaches we considered for the 8 swing events, why we chose SwingNet, and how the choice compares on accuracy, phone speed and licensing. Every number below is measured unless it says otherwise, and links to where it came from.

## The short answer

- **What ships:** the app finds swings and cuts clips with our own pose rule, and reports the 8 events as fixed offsets from that rule. It is all our own work and has no licence limit. It runs live on the phone's CPU.
- **What we add as a research baseline:** SwingNet with our changes ("v6"), run on each saved clip after it is cut. It is much more accurate on six of the eight events. It is CC BY-NC 4.0, so it is disclosed here as a baseline, not proposed for a commercial product as it stands.
- **Both are in the output.** `events` in `swings.json` is always the rule's. SwingNet's times are written beside it as `x_swingnet` when the model files are present.

## The approaches

| Approach | What it is | Whose work |
|---|---|---|
| **Rule + fixed offsets** (shipped) | Six pose joints from MediaPipe Pose Lite (Android) or Apple Vision (iOS). The rule finds address, top and impact from hand speed and height; the 8 events are fixed offsets from those three | Ours |
| **SwingNet** | McNally et al. 2019: MobileNetV2 image layers and a two-way LSTM over the frames of a clip, one most likely frame per event | Theirs, unchanged |
| **v6** (our SwingNet pipeline) | SwingNet, plus: the rule cuts the clip and crops the golfer from pose; our fine-tuned sequence layers for address, toe-up and mid-backswing; events forced into order; a timing prior on address and finish | Ours on top of theirs |
| Stillness in the video for address and finish | Place them at the edge of the still stretch, from frame-to-frame change | Ours, dropped |
| Priors refitted on GolfDB's training labels | v6's two timing priors fitted to GolfDB instead of the owner's marks | Ours, dropped |
| **New sequence network** trained on GolfDB's training clips | A small two-way GRU on SwingNet's image features, motion and v6's probabilities, trained to pick one frame per event | Ours. Research result, Mac and Colab only |

Other things tried for address and finish and dropped, all on the owner's marks: hands-still from pose, start of the probability plateau, probability-weighted mean, a fixed shift ([`results/swingnet_ft/third_round_summary.md`](../results/swingnet_ft/third_round_summary.md)).

## Accuracy

**GolfDB test split, 191 real-time clips**, scored GolfDB's way (within 1 frame at 30 fps for almost every clip). The clip is the one our rule cuts with pose at 8 fps, as the vivo runs it. A clip the rule didn't find scores 0. Source: [`results/golfdb/README.md`](../results/golfdb/README.md).

| Events from | PCE, all 8 | Middle six | Address | Finish | Impact |
|---|---|---|---|---|---|
| Rule + fixed offsets | 48.6% | 55.5% | 25% | 31% | 65% |
| SwingNet | 70.4% | not computed | 21% | 12% | 96% |
| **v6** | **73.6%** | **88.1%** | **35%** | 25% | 96% |
| SwingNet on GolfDB's own window and crop | 72.4% | 90.1% | 20% | 18% | 97% |
| New sequence network (research, not on a phone) | 77.4% | 91.7% | 37% | 32% | 96% |

The new network's row is from a separate run on re-downloaded videos, where v6 scored 73.6% with address 32% and finish 27%; compare it with those. It is the fourth disclosed scoring of the test clips, from one training run with one seed, and the model was chosen on a validation split of GolfDB's training clips ([`results/golfdb/README.md`](../results/golfdb/README.md)).

**Address and finish within ±100 ms**, GolfAI's additional measure, same clips:

| Events from | Address within ±100 ms | Finish within ±100 ms | Address, mean error | Finish, mean error |
|---|---|---|---|---|
| Rule + fixed offsets | 43% | **50%** | 184 ms | **164 ms** |
| SwingNet | 33% | 23% | 301 ms | 295 ms |
| **v6** | **49%** | 38% | **149 ms** | 184 ms |

**A check on our own range videos, not the accuracy reference.** The owner's marks were used to fit the offsets, priors and fine-tune, so they are fitting data; GolfDB's labels above are the reference. On 56 swings marked without seeing any proposal, within 2 frames ([`results/swingnet_ft/held_out_summary.md`](../results/swingnet_ft/held_out_summary.md)): v6's address is right on 20 against SwingNet's 14, with a median error of 67 ms against 133 ms. Impact is 48 of 56 for both.

What the numbers say:

- **v6 beats the fixed offsets by 25 points of PCE** on the phone's own clips. Impact goes from 65% to 96%.
- **SwingNet doesn't depend on the phone's pose rate.** It reads the video frames of the clip. The offsets lose accuracy as pose slows (54.5% with pose on every frame, 48.6% at 8 fps).
- **Our changes add about 3 points to SwingNet**, all on address and finish.
- **Training a new sequence network on GolfDB's own training clips adds about 4 more** (73.6 → 77.4% in the same run), mostly on top (76 → 90%). It runs on the Mac only.
- **Address and finish stay weak for every method**: about half right at ±100 ms. Both are held poses lasting many frames. On finish, our plain offsets do better than either network.
- **Slow-motion clips are outside the design.** The rule assumes real time and v6's priors are in real milliseconds; a phone at the range records in real time. Slow-motion scores are in the GolfDB results file.

The dropped ideas gave no gain: stillness tied on address and lost on finish ([`motion_events.md`](../results/swingnet_ft/motion_events.md)), and GolfDB-fitted priors moved real-time PCE from 73.6% to 73.2% (a disclosed second scoring of the test clips). A first try at the new sequence network, on only 118 training clips because YouTube blocked downloads, gave no gain (73.2%); with 812 clips it gave 77.4%.

## Speed on the phone

| | Rule + fixed offsets | v6 (SwingNet) |
|---|---|---|
| When it runs | Live, on every pose frame | After each clip is saved |
| iPad Air 4, per swing | No extra work beyond pose (about 19 ms a pose frame, 8 to 12 pose fps) | **8.2 s a clip, median** (decode and crop 6.6 s, image layers 1.3 s, sequence layers 0.4 s) |
| Effect on live capture, 40-minute session | Baseline | Same 169 swings found, 0 clips lost; pose skipped 355 of 72,295 frames against 1; heat stayed nominal |
| App size added | None | About 34 MB (image layers 8.9 MB, sequence weights 25 MB) |
| vivo V2040, ye40, 40 min, plugged in | 6.39 pose fps, 175 clips, 0 lost | **17.0 s a clip, median** (decode 3.6 s, image layers 3.1 s, sequence layers 10.2 s). Pose rate not lower (6.68 fps), 172 clips, 0 lost, all 172 with `x_swingnet`, peak 36.2 °C, no throttling. Clips come every 14 s, so a backlog builds: 36 clips at the video's end, cleared 9 min later ([NOTES](../results/android-swingnet/NOTES.md)) |

- The iPad figures are one run of one video on a Debug build, plugged in ([`results/ipad_swingnet/NOTES.md`](../results/ipad_swingnet/NOTES.md)). 80% of the time is an unoptimised crop loop, so a Release build should be faster. That is inferred, not timed.
- SwingNet kept up on the iPad: it was busy 58% of the session and nothing was left over at the end.
- No battery number exists for either device with SwingNet.

## Licensing

| Part | Licence | Effect |
|---|---|---|
| Swing rule, offsets, app code | Ours | No limit |
| MediaPipe Pose Lite (Android) | Apache 2.0 | Commercial use allowed |
| Apple Vision body pose (iOS) | Part of iOS | Commercial use allowed in an iOS app |
| GolfDB dataset and SwingNet's weights | **CC BY-NC 4.0** | Non-commercial only, with attribution |
| Our v6 fine-tune and priors | Derived from SwingNet's weights, so the same CC BY-NC 4.0 limit | Trained on our 7 range videos and the owner's marks; it never saw a GolfDB test clip |

- **Pretrained weights used:** SwingNet's published `swingnet_1800.pth.tar` (trained by its authors on GolfDB), and through it MobileNetV2's ImageNet weights. MediaPipe's and Apple's pose models are used as shipped.
- **No GolfDB video or frame is in the repo**, only scores. The model files are not committed either.
- **For a commercial product**, the route would be to train the same kind of network from scratch on footage GolfAI owns. Nothing in the app depends on SwingNet's weights: without the model files it builds and runs with the rule alone.

## Why SwingNet

1. **It is the published baseline for exactly these 8 events**, with a public test split, so our numbers can be compared with anyone's.
2. **It is small enough for a phone.** MobileNetV2 at 160 px ran on the iPad beside live capture without losing a swing.
3. **It fixes the rule's real weakness.** The rule sees six joints a few times a second and never sees the club. SwingNet sees the club in every frame, which is what toe-up and impact are defined by.
4. **It needed no large new labelled set** to get a first result; the fine-tune used only the owner's marks on our 7 range videos.

We did not train or test any other published event network. The choice was between our own pose rule and the one public model built for this task, not a survey.

## What is not measured

- SwingNet's battery use and unplugged heat on the vivo (its run was plugged in), how long a backlog grows in a longer session, and a Release build on any device.
- The new sequence network on any phone, and how much its gain varies between training runs.
- Accuracy of the on-device SwingNet output against a person's marks. The iPad's times agree with the Mac's on 94% of events within one frame, which shows the two implementations agree, not that either is right.
