# Outputs

One folder per test video, in GolfAI's recommended layout:

```text
outputs/<video_id>/swings.json          the vivo V2040 run (Android, the target phone)
outputs/<video_id>/clips/sw_001.mp4     its clips (not in git, see below)
outputs/<video_id>/x_ipad/swings.json   the same video on an iPad Air 4 (the iOS port)
outputs/ye40/x_vivo_swingnet/swings.json   ye40 on the vivo with SwingNet on the phone
```

Every `swings.json` is a `swing_manifest` for Lane 1A in the pack's envelope: all 8 events for every swing, with `t_ms`, `frame`, `t_uncertainty_ms`, `conf` and `status`.

## How they are made

The app writes its own `swings.json` on the device. [`tools/package_outputs.py`](../tools/package_outputs.py) wraps that file in the envelope. It detects nothing again; the one change is the event ordering described below:

```bash
python tools/package_outputs.py results/android-curveball outputs --commit 178228d
```

```bash
python tools/package_outputs.py results/ipad_v5 outputs --sub x_ipad --commit 178228d
```

`ye40/x_ipad` comes from `results/ipad_swingnet` (commit `e64d9f5`), the one run with SwingNet on the device.

`ye40/x_vivo_swingnet` is the same video on the vivo with SwingNet on (`results/android-swingnet/ye40-rerun`, Keshav, 17 Nov, plugged in): 172 swings, all with `x_swingnet`. Made with `python tools/package_outputs.py results/android-swingnet outputs --sub x_vivo_swingnet --commit 12b9327 --only ye40-rerun`.

## Field mapping

| In the manifest | From the device's file | Note |
|---|---|---|
| `swing_id` `sw_001` | `swing_001` | Renamed to the pack's form |
| `start_ms`, `end_ms`, `start_frame`, `end_frame` | The swing's address and finish | The swing itself |
| `clip.start_ms` … `clip.end_frame` | `start_ms` … `end_frame` | The saved clip, which starts 750 ms before the rule's address |
| `conf` | `confidence` | 0 to 1, not a calibrated probability |
| `type`: null, `type_reason` | `classification: "unknown"` | The app can't tell a shot from a practice swing |
| `events.<name>.status` `ok` | `detected` | Only `top` is found directly |
| `events.<name>.status` `estimated`, `reason: "x_fixed_offset"` | `estimated` | A fixed offset from the rule's address, top or impact; `x_method` says which |
| `events.<name>.t_uncertainty_ms` | Not on the device | Median error of that event on GolfDB's 191 real-time test clips at the nearest pose rate. The same for every swing |
| `view`, `handedness` (top level) | `camera_view`, `handedness` per swing | The most common value; each swing keeps its own as `x_view`, `x_handedness` |
| `data.device` | `x_device` and `telemetry.csv` | `battery_used_pct` is null when the device was charging |
| `x_tempo`, `x_short_finish`, `x_swingnet` | The same | Our own fields |

## What is honestly missing

Each manifest lists these under `issues`:

- **Shot or practice swing** is not detected (`type` is null).
- **Rejected candidates** are not recorded.
- **Events moved to keep their order.** The events are fixed offsets from three anchors, and on a short backswing two of them cross: toe-up came after mid-backswing, or top after mid-downswing, on 31 of the vivo's 422 swings and 52 of the iPad's 381. From 17 Nov the app keeps the 8 in order around the rule's own top and inside the clip (`orderedEventTimes` in `ResultFile.kt` and `SwingCore.swift`). These runs were made before that, so the packager applies the same rule. A moved event has `x_moved: true`, and it shares its time with its neighbour.
- **Battery** is null for every run here: the devices were plugged in.
- **`view_conf` and `handedness_conf`** are null: the rule gives no score.

## Clips

The clips are too large for git (about 0.2 to 0.8 GB per video). They are on Google Drive in the same layout: [outputs folder](https://drive.google.com/drive/folders/1C1PyxjnEYN6O_e4UB41Gs77sI5_3j4Jb). Each device clip `swing_NNN.mp4` is `clips/sw_NNN.mp4` here. With the clips on disk, `--clips "data/sessions/{video}/<run>/clips"` copies and renames them into place.
