#!/bin/bash
# Runs videos through the iPhone or iPad app one at a time, so the device only ever holds one.
# For each: push the video, run it at normal speed, pull the results, then free the space.
#
#   tools/run_sessions.sh <device-udid> <label> name[:x,y,w,h] ...
#   tools/run_sessions.sh 00008101-0002441024E1401E ipad pro27 korda24:0.25,0,0.37,1
#
# Reads data/sessions/<name>/video.mp4 and writes data/sessions/<name>/<label>/.
# A session that already has a DONE file there is skipped, so running it again carries on.
# Keep the device unlocked and the Mac awake.
set -u
device=$1; label=$2; shift 2
bundle=com.anishmanchanda.swingcapture
cd "$(dirname "$0")/.."

ctl() { xcrun devicectl device "$@" --device "$device" --domain-type appDataContainer --domain-identifier "$bundle"; }

# devicectl fails while the device is locked or waking up, so keep trying for about 15 minutes.
retry() {
    for _ in $(seq 1 30); do
        "$@" > /tmp/run_sessions.$$ 2>&1 && ! grep -q ERROR /tmp/run_sessions.$$ && return 0
        sleep 30
    done
    grep -m1 ERROR /tmp/run_sessions.$$
    return 1
}

launch() { retry xcrun devicectl device process launch --device "$device" --terminate-existing "$bundle" -- "$@"; }

for item in "$@"; do
    name=${item%%:*}
    area=""; [[ "$item" == *:* ]] && area="|${item#*:}"
    out=data/sessions/$name/$label
    [ -f "$out/DONE" ] && { echo "$name: already done"; continue; }
    mkdir -p "$out/clips"
    # iOS's "available" space includes what it may not clear in time: beginner seems to have run out at 16 min, starting with 36 MB really free.
    # 1 GB leaves room for the clips: raw44, the busiest, made 132 of about 5 MB in 44 minutes.
    need=$(( $(stat -f %z "data/sessions/$name/video.mp4") + 1000000000 ))
    # Space freed by the last video takes a while to show (675 MB read just after, 1651 MB moments later), so wait for it.
    for _ in $(seq 1 10); do
        free=$(ideviceinfo -u "$device" -q com.apple.disk_usage 2>/dev/null | awk '/^AmountDataAvailable/ {print $2}')
        { [ -z "$free" ] || [ "$free" -ge "$need" ]; } && break
        sleep 30
    done
    if [ -n "$free" ] && [ "$free" -lt "$need" ]; then
        echo "$(date +%H:%M:%S) $name: skipped, $((free / 1000000)) MB free and it needs $((need / 1000000)) MB"
        continue
    fi
    echo "$(date +%H:%M:%S) $name: pushing"

    list=$(mktemp)
    echo "$name|$name.mp4$area" > "$list"
    retry ctl copy to --source "$list" --destination "Documents/$name.txt" || { echo "$name: couldn't push the list"; exit 1; }
    retry ctl copy to --source "data/sessions/$name/video.mp4" --destination "Documents/$name.mp4" || { echo "$name: couldn't push the video"; exit 1; }
    rm -f "$list"

    echo "$(date +%H:%M:%S) $name: running"
    launch -queue "$name.txt" -remove "sessions/$name" || { echo "$name: couldn't launch"; exit 1; }

    # Allow twice the video's length before calling it stuck.
    seconds=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "data/sessions/$name/video.mp4" | cut -d. -f1)
    deadline=$(( $(date +%s) + seconds * 2 + 300 ))
    # The app adds to telemetry.csv every 30 s, so five minutes with no change means it died or was sent away.
    state=""; changed=$(date +%s); complete=1
    until ctl info files --subdirectory "Documents/sessions/$name" 2>/dev/null | grep -q "^DONE"; do
        now=$(ctl info files --subdirectory "Documents/sessions/$name" 2>/dev/null | grep "^telemetry.csv")
        [ -n "$now" ] && [ "$now" != "$state" ] && { state=$now; changed=$(date +%s); }
        if [ "$(date +%s)" -gt "$deadline" ] || [ $(( $(date +%s) - changed )) -gt 300 ]; then
            echo "$(date +%H:%M:%S) $name: app stopped, keeping what it saved and moving on"
            complete=0
            break
        fi
        sleep 30
    done

    echo "$(date +%H:%M:%S) $name: pulling"
    for f in result.json swings.json telemetry.csv landmarks.csv; do
        retry ctl copy from --source "Documents/sessions/$name/$f" --destination "$out/$f" || { echo "$name: couldn't pull $f"; exit 1; }
    done
    ctl copy from --source "Documents/sessions/$name/errors.txt" --destination "$out/errors.txt" >/dev/null 2>&1
    expected=$(python3 -I -c "import json,sys; print(sum(1 for s in json.load(open(sys.argv[1]))['swings'] if s.get('clip')))" "$out/result.json")
    for clip in $(ctl info files --subdirectory "Documents/sessions/$name/clips" 2>/dev/null | grep -oE "^(swing|test)_[0-9]+\.mp4"); do
        retry ctl copy from --source "Documents/sessions/$name/clips/$clip" --destination "$out/clips/$clip" || { echo "$name: couldn't pull $clip"; exit 1; }
    done
    pulled=$(ls "$out"/clips/swing_*.mp4 2>/dev/null | wc -l | tr -d ' ')
    # Nothing is removed from the device unless every clip the result file lists reached the Mac.
    # A crashed run's result file can be up to 30 s older than its clips, so a count check means nothing there.
    if [ "$complete" = 0 ]; then
        launch -remove "$name.mp4,$name.txt,sessions/$name" || echo "$name: couldn't free the space"
        echo "$(date +%H:%M:%S) $name: incomplete, $pulled clips; no DONE, so running this again retries it"
        continue
    fi
    if [ "$pulled" != "$expected" ]; then echo "$name: pulled $pulled clips of $expected, leaving them on the device"; exit 1; fi
    touch "$out/DONE"

    # Launching with -remove deletes the video and the session; an empty queue then does nothing further.
    launch -remove "$name.mp4,$name.txt,sessions/$name" || echo "$name: couldn't free the space"
    echo "$(date +%H:%M:%S) $name: done, $pulled clips"
done
echo "$(date +%H:%M:%S) all finished"
