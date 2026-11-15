#!/usr/bin/env python3
"""Runs the test videos through the Android app at normal speed, one at a time. Works on Windows, Mac and Linux.

  python tools/run_android.py fetch                 download the test videos (needs yt-dlp)
  python tools/run_android.py run <label>           run every video still unfinished; run again to carry on
  python tools/run_android.py run <label> lefty16   run only these
  python tools/run_android.py pull <label>          copy camera sessions from the phone
  python tools/run_android.py --self-test

Full clips go to data/sessions/<video>/<label>/, which git ignores. The small files go to results/<label>/<video>/,
which is meant to be committed. Uses only the Python standard library. Set ADB if adb isn't on PATH.
"""
import csv
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

PACKAGE = "golfai.capture"
REMOTE = f"/sdcard/Android/data/{PACKAGE}/files"
ROOT = Path(__file__).resolve().parent.parent
POLL_S = 30
STALL_S = 300          # telemetry.csv grows every 30 s, so this long without growth means the session stopped
CLIP_ROOM = 1_000_000_000
MAX_BATTERY_C = 45.0   # stop to protect the phone
MAX_THERMAL = 4        # Android's THERMAL_STATUS_CRITICAL

# name: (YouTube id, hitting area as x,y,w,h or None, size of the copy used for the iPad and iPhone runs)
SESSIONS = {
    "lefty16": ("M4uSoyRvSKg", None, 200293496),
    "korda24": ("3w6PMBnDHSI", "0.25,0,0.37,1", 328953183),
    "rory40": ("4Fo0bwQj4s0", "0,0,0.58,1", 421262939),
    "hcp15": ("xBk0gLUZ3UQ", None, 546157819),
    "raw44": ("yV8u6ViwBTA", None, 577833776),
    "pro27": ("SnhkvJe5RI8", None, 614197479),
    # held-out test videos, added 13 Nov: no model or setting was fitted on them
    "johnnydtl29": ("GkmKZveFD8M", None, 631934439),   # down the line, portrait, 60 fps
    "johnnyfo29": ("U1yf9pn80Zo", None, 419000627),    # same golfer, also down the line despite the "fo" name (checked by eye 16 Nov), portrait, 30 fps
    "ye40": ("vfRcFU3u5o0", None, 510737893),          # face-on, portrait, indoor bay
    "adam22": ("UJ1gZ2tkZhc", None, 241009786),        # backlit silhouette, 60 fps
}
SMALL_FILES = ["result.json", "swings.json", "telemetry.csv", "system_temps.csv", "landmarks.csv"]


def find_adb():
    if os.environ.get("ADB"):
        return os.environ["ADB"]
    if shutil.which("adb"):
        return "adb"
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or os.path.join(
        os.environ.get("LOCALAPPDATA", ""), "Android", "Sdk")
    return str(Path(sdk) / "platform-tools" / ("adb.exe" if os.name == "nt" else "adb"))


ADB = find_adb()


def adb(*args, check=False):
    done = subprocess.run([ADB, *args], capture_output=True, text=True, errors="replace")
    if check and done.returncode != 0:
        raise RuntimeError(f"adb {' '.join(args)}: {done.stderr.strip() or done.stdout.strip()}")
    return done.stdout


def shell(*args):
    return adb("shell", *args)


def say(text):
    print(f"{time.strftime('%H:%M:%S')} {text}", flush=True)


def parse_free_bytes(df_output):
    """Available bytes from `df -k`."""
    return int(df_output.strip().splitlines()[-1].split()[3]) * 1024


def parse_battery_c(dumpsys_output):
    found = re.search(r"temperature:\s*(\d+)", dumpsys_output)
    return int(found.group(1)) / 10 if found else None


def parse_thermal(dumpsys_output):
    found = re.search(r"Thermal Status:\s*(\d+)", dumpsys_output)
    return int(found.group(1)) if found else None


def size_of(path):
    text = shell("stat", "-c", "%s", path).strip()
    return int(text) if text.isdigit() else None


def exists(path):
    return "yes" in shell(f"[ -e '{path}' ] && echo yes")


def describe_phone(label):
    keys = ["ro.product.manufacturer", "ro.product.model", "ro.soc.model", "ro.board.platform",
            "ro.build.version.release", "ro.product.cpu.abi"]
    info = {k: shell("getprop", k).strip() for k in keys}
    found = re.search(r"MemTotal:\s*(\d+)", shell("cat", "/proc/meminfo"))
    info["ram_gb"] = round(int(found.group(1)) / 1e6, 1) if found else None
    out = ROOT / "results" / label
    out.mkdir(parents=True, exist_ok=True)
    (out / "phone.json").write_text(json.dumps(info, indent=1) + "\n")
    return info


def fetch(names):
    for name in names or SESSIONS:
        video = ROOT / "data" / "sessions" / name / "video.mp4"
        if video.exists():
            say(f"{name}: already downloaded")
            continue
        video.parent.mkdir(parents=True, exist_ok=True)
        say(f"{name}: downloading")
        # H.264 only: the app can't cut clips from VP9. Video only, so no ffmpeg is needed.
        # Both sides capped at 1920 so portrait videos (1080x1920) get full resolution; height<=1080 alone gave them 480p.
        subprocess.run([sys.executable, "-m", "yt_dlp", "-f", "bestvideo[vcodec^=avc1][height<=1920][width<=1920]",
                        "-o", str(video), f"https://www.youtube.com/watch?v={SESSIONS[name][0]}"], check=True)
        expected = SESSIONS[name][2]
        if video.stat().st_size != expected:
            say(f"{name}: {video.stat().st_size} bytes, the Mac's copy was {expected}; say so when comparing devices")


def copy_small(source, label, name):
    target = ROOT / "results" / label / name
    target.mkdir(parents=True, exist_ok=True)
    for file in SMALL_FILES + ["errors.txt"]:
        if (source / file).exists():
            shutil.copy(source / file, target / file)


def watch(name, log_path):
    """Waits for the session to finish. Returns "done", "stopped" or "too hot"."""
    remote = f"{REMOTE}/sessions/{name}"
    last_size, changed = None, time.time()
    with open(log_path, "w", newline="") as log_file:
        log = csv.writer(log_file)
        log.writerow(["time", "battery_c", "thermal_status"])
        while True:
            time.sleep(POLL_S)
            battery = parse_battery_c(shell("dumpsys", "battery"))
            thermal = parse_thermal(shell("dumpsys", "thermalservice"))
            log.writerow([time.strftime("%H:%M:%S"), battery, thermal])
            log_file.flush()
            if exists(f"{remote}/DONE"):
                return "done"
            if (battery or 0) >= MAX_BATTERY_C or (thermal or 0) >= MAX_THERMAL:
                return "too hot"
            size = size_of(f"{remote}/telemetry.csv")
            if size != last_size:
                last_size, changed = size, time.time()
            if time.time() - changed > STALL_S or not shell("pidof", PACKAGE).strip():
                return "stopped"


def run_one(name, label):
    """Returns True if the run should carry on to the next video."""
    video = ROOT / "data" / "sessions" / name / "video.mp4"
    out = video.parent / label
    if (out / "DONE").exists():
        say(f"{name}: already done")
        return True
    if not video.exists():
        say(f"{name}: no video; run fetch first")
        return True
    free = parse_free_bytes(shell("df", "-k", "/sdcard"))
    need = video.stat().st_size + CLIP_ROOM
    if free < need:
        say(f"{name}: skipped, {free // 10**6} MB free and it needs {need // 10**6} MB")
        return True
    out.mkdir(parents=True, exist_ok=True)

    say(f"{name}: pushing")
    remote_video = f"{REMOTE}/{name}.mp4"
    adb("push", str(video), remote_video, check=True)
    shell("rm", "-rf", f"{REMOTE}/sessions/{name}")
    start = ["am", "start", "-S", "-n", f"{PACKAGE}/.MainActivity", "--es", "video", remote_video, "--es", "session", name]
    area = SESSIONS.get(name, (None, None))[1]
    if area:
        start += ["--es", "roi", area]
    shell(*start)
    say(f"{name}: running, keep the phone awake and don't switch apps")
    outcome = watch(name, out / "system_temps.csv")
    shell("am", "force-stop", PACKAGE)

    say(f"{name}: pulling ({outcome})")
    adb("pull", f"{REMOTE}/sessions/{name}/.", str(out), check=True)
    copy_small(out, label, name)
    if outcome != "done":
        (out / "DONE").unlink(missing_ok=True)
        shell("rm", "-rf", remote_video, f"{REMOTE}/sessions/{name}")
        say(f"{name}: INCOMPLETE ({outcome}). Saved what it had; running again retries it")
        return outcome != "too hot"

    swings = json.loads((out / "result.json").read_text())["swings"]
    expected = sum(1 for s in swings if s.get("clip"))
    pulled = len(list((out / "clips").glob("swing_*.mp4")))
    if pulled != expected:
        (out / "DONE").unlink(missing_ok=True)
        say(f"{name}: pulled {pulled} clips of {expected}; left on the phone, stopping")
        return False
    shell("rm", "-rf", remote_video, f"{REMOTE}/sessions/{name}")
    say(f"{name}: done, {pulled} clips")
    return True


def run(label, names):
    if "device" not in adb("get-state"):
        sys.exit("No phone found. Connect it, allow USB debugging, and check `adb devices`.")
    say(f"phone: {describe_phone(label)}")
    # The app's folder only exists after its first launch.
    shell("am", "start", "-n", f"{PACKAGE}/.MainActivity")
    time.sleep(3)
    shell("am", "force-stop", PACKAGE)
    for name in names or SESSIONS:
        if not run_one(name, label):
            sys.exit(f"Stopped at {name}.")
    say("all finished")


def pull(label):
    describe_phone(label)
    for name in shell("ls", f"{REMOTE}/sessions").split():
        if not re.fullmatch(r"s\d{8}-\d{6}", name):  # camera sessions are named by time
            continue
        out = ROOT / "data" / "camera" / label / name
        out.mkdir(parents=True, exist_ok=True)
        adb("pull", f"{REMOTE}/sessions/{name}/.", str(out), check=True)
        copy_small(out, label, name)
        say(f"{name}: copied to {out}")
    (ROOT / "results" / label / "battery_after_camera.txt").write_text(shell("dumpsys", "battery"))


def self_test():
    assert parse_free_bytes("Filesystem 1K-blocks Used Available Use% Mounted\n/dev/fuse 100 40 2000 3% /sdcard\n") == 2048000
    assert parse_battery_c("  level: 80\n  temperature: 317\n") == 31.7
    assert parse_battery_c("nothing") is None
    assert parse_thermal("IsStatusOverride: false\nThermal Status: 2\n") == 2
    print("ok")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["--self-test"]:
        self_test()
    elif args[:1] == ["fetch"]:
        fetch(args[1:])
    elif args[:1] == ["run"] and len(args) >= 2:
        run(args[1], args[2:])
    elif args[:1] == ["pull"] and len(args) == 2:
        pull(args[1])
    else:
        sys.exit(__doc__)
