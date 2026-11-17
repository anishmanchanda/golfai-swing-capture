"""ye40 SwingNet rerun: same push and launch as tools/run_android.py run_one, but waits for the app's own DONE
file (the SwingNet backlog) instead of giving up after 300 s without telemetry growth. Keeps the runner's heat stop.
Uses the runner's own helpers; does not change the runner. Usage: python rerun_swingnet.py <repo> <out_name>"""
import csv
import shutil
import sys
import time
from pathlib import Path

repo, out_name = Path(sys.argv[1]), sys.argv[2]
sys.path.insert(0, str(repo / "tools"))
import run_android as r  # noqa: E402

NAME = "ye40"
POST_VIDEO_WAIT_S = 20 * 60  # the app's own backlog limit is 15 min; 5 min margin
remote = f"{r.REMOTE}/sessions/{NAME}"
video = repo / "data" / "sessions" / NAME / "video.mp4"
out = video.parent / out_name
out.mkdir(parents=True, exist_ok=True)
results = repo / "results" / "android-swingnet" / "ye40-rerun"
results.mkdir(parents=True, exist_ok=True)

r.say(f"phone: {r.describe_phone('android-swingnet')}")
r.shell("am", "start", "-n", f"{r.PACKAGE}/.MainActivity")
time.sleep(3)
r.shell("am", "force-stop", r.PACKAGE)
r.say(f"{NAME}: pushing")
remote_video = f"{r.REMOTE}/{NAME}.mp4"
r.adb("push", str(video), remote_video, check=True)
r.shell("rm", "-rf", remote)
r.shell("am", "start", "-S", "-n", f"{r.PACKAGE}/.MainActivity", "--es", "video", remote_video, "--es", "session", NAME)
r.say(f"{NAME}: running")

outcome = None
last_size, changed, stalled_since = None, time.time(), None
with open(out / "system_temps.csv", "w", newline="") as log_file:
    log = csv.writer(log_file)
    log.writerow(["time", "battery_c", "thermal_status"])
    while outcome is None:
        time.sleep(r.POLL_S)
        battery = r.parse_battery_c(r.shell("dumpsys", "battery"))
        thermal = r.parse_thermal(r.shell("dumpsys", "thermalservice"))
        log.writerow([time.strftime("%H:%M:%S"), battery, thermal])
        log_file.flush()
        if r.exists(f"{remote}/DONE"):
            outcome = "done"
        elif (battery or 0) >= r.MAX_BATTERY_C or (thermal or 0) >= r.MAX_THERMAL:
            outcome = "too hot"
        elif not r.shell("pidof", r.PACKAGE).strip():
            outcome = "app not running"
        else:
            size = r.size_of(f"{remote}/telemetry.csv")
            if size != last_size:
                last_size, changed = size, time.time()
                stalled_since = None
            elif time.time() - changed > r.STALL_S and stalled_since is None:
                stalled_since = changed
                r.say(f"{NAME}: telemetry stopped growing (video over or stalled); waiting for DONE, up to {POST_VIDEO_WAIT_S // 60} min")
            if stalled_since is not None and time.time() - stalled_since > POST_VIDEO_WAIT_S:
                outcome = "no DONE within wait"

r.say(f"{NAME}: outcome {outcome}; pulling")
if outcome != "done":
    r.shell("am", "force-stop", r.PACKAGE)
r.adb("pull", f"{remote}/.", str(out), check=True)
for f in r.SMALL_FILES + ["errors.txt"]:
    if (out / f).exists():
        shutil.copy(out / f, results / f)
r.say(f"{NAME}: pulled to {out}; small files in {results}. Session left on the phone.")
