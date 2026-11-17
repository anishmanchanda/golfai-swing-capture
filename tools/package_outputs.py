"""Packages a device run into GolfAI's submission layout: outputs/<video_id>/swings.json (+ clips/).

The phone writes its own swings.json (shared/.../ResultFile.kt, ios/Core/SwingCore.swift). This turns that file,
unchanged in content, into the curveball pack's `swing_manifest` envelope, so another program can read it without
knowing our field names. The field mapping is in outputs/README.md.

    python tools/package_outputs.py results/android-curveball outputs --commit 178228d
    python tools/package_outputs.py results/ipad_v5 outputs --sub x_ipad --commit <hash>
    python tools/package_outputs.py results/android-curveball outputs --clips "data/sessions/{video}/android/clips"

Nothing is detected again here: every number comes from the device's files or from results/golfdb/scores.json.
The one change is the event ordering the app itself applies from 17 Nov, marked x_moved.
"""
import argparse
import csv
import json
import shutil
import statistics as st
import subprocess
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EVENTS = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
YOUTUBE = {  # tools/run_android.py SESSIONS: id and the size in bytes of the H.264 file the devices played
    "lefty16": ("M4uSoyRvSKg", 200293496), "johnnydtl29": ("GkmKZveFD8M", 631934439),
    "johnnyfo29": ("U1yf9pn80Zo", 419000627), "ye40": ("vfRcFU3u5o0", 510737893), "adam22": ("UJ1gZ2tkZhc", 241009786),
}


def uncertainty(pose_fps):
    """Median |error| per event in ms on GolfDB's 191 real-time test clips, at the pose rate nearest the device's."""
    scores = json.loads((ROOT / "results/golfdb/scores.json").read_text())
    rate = "low" if pose_fps < 11 else "mid" if pose_fps < 22 else "full"  # the rule at 8, 15 and 30 pose fps
    rows = [s[rate] for s in scores.values() if s["slow"] == 0 and s[rate].get("found")]
    return [round(st.median(abs(r["err_ms"][k]) for r in rows), 1) for k in range(8)], {"low": 8, "mid": 15, "full": 30}[rate]


def majority(values):
    values = [v for v in values if v]
    if not values:
        return None, None
    top = max(set(values), key=values.count)
    return top, round(values.count(top) / len(values), 2)


def telemetry(path):
    rows = list(csv.DictReader(path.open())) if path.exists() else []
    if not rows:
        return {}
    last, out = rows[-1], {}
    temps = [float(r["battery_temp_c"]) for r in rows if r.get("battery_temp_c") not in (None, "")]
    if temps:
        out["max_temp_c"] = max(temps)
    else:
        out["max_temp_c"] = None
        out["max_temp_c_reason"] = "iOS reports only a thermal state, not a temperature"
        out["x_thermal_states"] = sorted({r["thermal_state"] for r in rows if r.get("thermal_state")})
    out["x_frames_dropped"] = int(last["frames_dropped"])
    out["x_lost_clips"] = int(last["lost_clips"])
    out["x_pose_runs"] = int(last["pose_runs"])
    return out


def package(run, video, dst, sub, commit, clips):
    src = json.loads((run / video / "swings.json").read_text())
    dev = src.get("x_device") or {}
    unc, unc_rate = uncertainty(dev.get("fps_processed") or 0)
    view, view_share = majority([s.get("camera_view") for s in src["swings"]])
    hand, hand_share = majority([s.get("handedness") for s in src["swings"]])
    vid = src["video_id"]
    out_dir = dst / vid / sub if sub else dst / vid
    issues = [
        "type is null for every swing: the app doesn't tell a shot from a practice swing (body pose can't see ball contact)",
        "candidates_rejected is empty: the app doesn't record the movements it turned down",
        "source_video.sha256 is null: the video is fetched from YouTube (samples/README.md), and a re-download may not be byte-identical",
        "clips are not in git; see outputs/README.md for where they are",
    ]
    swings = []
    for s in src["swings"]:
        sid = "sw_%03d" % s["order"]
        events = {}
        # Runs made before the app kept its events in order (orderedEventTimes in ResultFile.kt, 17 Nov) get the same
        # rule here: the rule's top stays, earlier events may not come after it, later ones not before, all inside the clip.
        raw = [s["events"][name]["t_ms"] for name in EVENTS]
        t = list(raw)
        for i in (2, 1, 0):
            t[i] = min(t[i], t[i + 1])
        for i in range(4, 8):
            t[i] = max(t[i], t[i - 1])
        t = [min(max(x, s["start_ms"]), s["end_ms"]) for x in t]
        frame_at = {s["events"][name]["t_ms"]: s["events"][name]["frame"] for name in EVENTS}
        frame_at.update({s["start_ms"]: s["start_frame"], s["end_ms"]: s["end_frame"]})
        for k, name in enumerate(EVENTS):
            e = s["events"][name]
            moved = t[k] != raw[k] or e.get("x_moved", False)
            ev = {"t_ms": t[k], "frame": frame_at[t[k]], "t_uncertainty_ms": unc[k], "conf": e["confidence"],
                  "status": "ok" if e["status"] == "detected" and not moved else "estimated"}
            if ev["status"] == "estimated":
                ev["reason"] = "x_fixed_offset"
            ev["x_method"] = e["x_method"] + ("; moved to keep the 8 events in order and inside the clip" if t[k] != raw[k] else "")
            if moved:
                ev["x_moved"] = True
            if e.get("frame_reason"):
                ev["x_frame_reason"] = e["frame_reason"]
            events[name] = ev
        sw = {
            "swing_id": sid, "order": s["order"],
            "start_ms": events["address"]["t_ms"], "end_ms": events["finish"]["t_ms"],
            "start_frame": events["address"]["frame"], "end_frame": events["finish"]["frame"],
            "conf": round(s["confidence"], 3),
            "type": None, "type_conf": None, "type_reason": s.get("classification_reason", "not_detected"),
            "x_view": s.get("camera_view"), "x_handedness": s.get("handedness"),
            "clip": {"path": f"clips/{sid}.mp4", "start_ms": s["start_ms"], "end_ms": s["end_ms"],
                     "start_frame": s["start_frame"], "end_frame": s["end_frame"], "frames_preserved": True}
            if s.get("clip_path") else None,
            "review": {"status": s["review"]["status"], "type": None, "by": s["review"].get("by"), "at": None, "note": None},
            "events": events,
        }
        if not s.get("clip_path"):
            sw["clip_reason"] = s.get("clip_path_reason", "clip not saved")
        for key in ("camera_view_reason", "handedness_reason", "frames_reason"):
            if s.get(key):
                sw["x_" + key] = s[key]
        for key in ("x_tempo", "x_short_finish", "x_swingnet"):
            if key in s:
                sw[key] = s[key]
        times = [events[e]["t_ms"] for e in EVENTS]
        flaws = [f"{EVENTS[i]} is after {EVENTS[i + 1]}" for i in range(7) if times[i] > times[i + 1]]
        if sw["clip"] and (s["start_ms"] > times[0] or times[-1] > s["end_ms"]):
            flaws.append("an event falls outside the clip")
        if flaws:  # can't happen after the ordering above; kept so a new kind of flaw is reported, not hidden
            sw["x_issues"] = flaws
            sw["review"]["status"] = "needs_review"
        swings.append(sw)
        if clips and s.get("clip_path"):
            from_file = ROOT / clips.format(video=video) / Path(s["clip_path"]).name
            if from_file.exists():
                (out_dir / "clips").mkdir(parents=True, exist_ok=True)
                shutil.copy(from_file, out_dir / "clips" / f"{sid}.mp4")
    battery = dev.get("battery_used_pct")
    device = {"model": dev.get("model"), "on_device": True,
              "fps_processed": round(dev["fps_processed"], 2) if dev.get("fps_processed") else None,
              "battery_used_pct": battery if battery is not None and battery >= 0 else None,
              "uploaded_mb": dev.get("uploaded_mb"),
              "full_video_mb": round(dev["full_video_mb"], 1) if dev.get("full_video_mb") else None,
              "session_ms": src.get("duration_ms"), **telemetry(run / video / "telemetry.csv")}
    if battery is not None and battery < 0:
        device["battery_used_pct_reason"] = "the device was plugged in and charging during this run"
    if any("x_swingnet" in s for s in swings):
        issues.append("x_swingnet holds SwingNet v6 event times computed on the device for each saved clip (CC BY-NC 4.0 weights, "
                      "research baseline); the events block is the rule's")
    moved = sum(any(e.get("x_moved") for e in s["events"].values()) for s in swings)
    if moved:
        issues.append(f"{moved} of {len(swings)} swings have an event moved to keep the 8 in order and inside the clip (x_moved on the event): "
                      "the events are fixed offsets from three anchors, and on a short backswing two of them cross")
    yt = YOUTUBE.get(vid)
    apple = any(name in str(dev.get("model")) for name in ("iPad", "iPhone"))
    manifest = {
        "schema_version": "0.1.0", "kind": "swing_manifest", "lane": "1A",
        "video_id": src["video_id"], "session_id": f"{run.name}_{video}", "swing_id": None,
        "source_video": {
            "type": "video", "file": src["source_video"], "sha256": None,
            "duration_ms": src.get("duration_ms"), "fps": round(src["fps"], 3) if src.get("fps") else None,
            "real_time_factor": 1.0,
            "x_youtube_id": yt[0] if yt else None, "x_size_bytes": yt[1] if yt else None,
            "x_played": "the file was decoded on the device at normal speed and fed to the app in place of the camera",
        },
        "view": view, "view_conf": None, "view_source": "detected",
        "x_view_note": f"the most common per-swing view ({view_share} of swings); view_conf is null because the rule gives no score",
        "handedness": hand, "handedness_conf": None, "handedness_source": "detected",
        "x_handedness_note": f"the most common per-swing value ({hand_share} of swings)",
        "x_time_base": src.get("time_base"),
        "created_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "producer": {
            "team": "Notfound",
            "method": "on-device body pose (6 joints) + a hand-height and hand-speed swing rule; "
                      "events are fixed offsets from the rule's address, top and impact",
            "code": {"repo": "https://github.com/anishmanchanda/golfai-swing-capture", "commit": commit},
            "models": [{"name": "Apple Vision body pose" if apple else "MediaPipe Pose Landmarker Lite", "task": "person_pose"}],
            "confidence_calibrated": False,
            "x_confidence": src.get("calibration"),
            "x_t_uncertainty": f"median |error| of that event on GolfDB's 191 real-time test clips with pose at {unc_rate} fps "
                               "(results/golfdb/README.md); the same for every swing, not a per-swing estimate",
            "x_packaged_by": "tools/package_outputs.py from " + str((run / video / "swings.json").relative_to(ROOT)),
        },
        "inputs": [{"kind": "source_video", "path": f"{'../' * (3 if sub else 2)}samples/{src['source_video']}", "sha256": None}],
        "artifacts": [],
        "data": {"swings": swings, "candidates_rejected": [], "device": device},
        "issues": issues,
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "swings.json").write_text(json.dumps(manifest, indent=1) + "\n")
    return len(swings), out_dir / "swings.json"


def check(path):
    """Fails loudly if a packaged manifest breaks the rules another program would rely on."""
    m = json.loads(path.read_text())
    assert m["kind"] == "swing_manifest" and m["lane"] == "1A"
    ids = [s["swing_id"] for s in m["data"]["swings"]]
    assert len(ids) == len(set(ids)), "duplicate swing_id"
    for s in m["data"]["swings"]:
        assert list(s["events"]) == EVENTS, s["swing_id"]
        times = [s["events"][e]["t_ms"] for e in EVENTS]
        assert all(t is not None for t in times), s["swing_id"]
        assert all(0 <= s["events"][e]["conf"] <= 1 for e in EVENTS), s["swing_id"]
        ordered = times == sorted(times) and (not s["clip"] or s["clip"]["start_ms"] <= times[0] and times[-1] <= s["clip"]["end_ms"])
        assert ordered or s.get("x_issues"), (s["swing_id"], "a flaw that isn't reported")
        assert ordered, (s["swing_id"], times)
    return sum(any(e.get("x_moved") for e in s["events"].values()) for s in m["data"]["swings"])


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("run", type=Path, help="a device run folder, e.g. results/android-curveball")
    p.add_argument("dst", type=Path, help="outputs")
    p.add_argument("--sub", default="", help="put the manifest in outputs/<video>/<sub>/ (a second device)")
    p.add_argument("--commit", default=None, help="the commit the device build was made from")
    p.add_argument("--only", default=None, help="package only this session folder, e.g. ye40-rerun")
    p.add_argument("--clips", default=None, help="repo-relative clips folder with {video} in it; copied and renamed to sw_NNN.mp4")
    a = p.parse_args()
    run = a.run.resolve()
    commit = a.commit or subprocess.run(["git", "rev-parse", "--short", "HEAD"], capture_output=True, text=True, cwd=ROOT).stdout.strip()
    for folder in sorted(run.iterdir()):
        if (folder / "swings.json").exists() and a.only in (None, folder.name):
            n, out = package(run, folder.name, a.dst.resolve(), a.sub, commit, a.clips)
            print(f"{folder.name}: {n} swings, {check(out)} with a moved event -> {out.relative_to(ROOT)}")
