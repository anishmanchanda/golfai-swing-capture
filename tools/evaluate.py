#!/usr/bin/env python3
"""Score a result file against hand labels, under the brief's measurements.

    python3 tools/evaluate.py labels/session_01.json results/session_01.json

Formats are defined in docs/TEST_PLAN.md. Standard library only.
"""
import argparse
import json
import statistics


def _overlap(a_start, a_end, b_start, b_end):
    return max(0, min(a_end, b_end) - max(a_start, b_start))


def match_swings(labels, detections):
    """Greedy largest-overlap matching; one detection can claim only one label."""
    pairs = sorted(
        (
            (_overlap(l["events_ms"]["address"], l["events_ms"]["finish"], d["start_ms"], d["end_ms"]), li, di)
            for li, l in enumerate(labels)
            for di, d in enumerate(detections)
        ),
        reverse=True,
    )
    matched, used_labels, used_detections = [], set(), set()
    for overlap, li, di in pairs:
        if overlap > 0 and li not in used_labels and di not in used_detections:
            matched.append((labels[li], detections[di]))
            used_labels.add(li)
            used_detections.add(di)
    return matched, used_labels, used_detections


def _spread(values):
    if not values:
        return None
    ordered = sorted(values)
    p90 = ordered[min(len(ordered) - 1, int(0.9 * len(ordered)))]
    return {"n": len(values), "median": statistics.median(values), "p90": p90}


def evaluate(label_file, result_file):
    all_labels = label_file["swings"]
    usable = [s for s in all_labels if s.get("usable", True)]
    # A clip of an unusable swing is neither a hit nor a false clip. Those labels may lack edges.
    unusable = [
        s for s in all_labels
        if not s.get("usable", True) and {"address", "finish"} <= s.get("events_ms", {}).keys()
    ]
    detections = result_file["swings"]

    matched, _, used_detections = match_swings(usable, detections)
    remaining = [d for i, d in enumerate(detections) if i not in used_detections]
    excused = match_swings(unusable, remaining)[2]
    false_clips = len(remaining) - len(excused)

    start_margin = [l["events_ms"]["address"] - d["start_ms"] for l, d in matched]
    end_margin = [d["end_ms"] - l["events_ms"]["finish"] for l, d in matched]
    # A clip holding only part of a swing is not a capture: M2 asks for address through finish.
    fully_captured = sum(s >= 0 and e >= 0 for s, e in zip(start_margin, end_margin))

    event_errors = {}
    for label, detection in matched:
        for name, truth in label["events_ms"].items():
            predicted = detection.get("events_ms", {}).get(name)
            if predicted is not None:  # left-out events aren't guesses, so they aren't scored
                event_errors.setdefault(name, []).append(abs(predicted - truth))

    kept_ms = sum(d["end_ms"] - d["start_ms"] for d in detections)
    duration = result_file.get("duration_ms") or label_file.get("duration_ms")

    return {
        "video": label_file.get("video"),
        "swings_labelled": len(usable),
        "captured": fully_captured,
        "partial": len(matched) - fully_captured,
        "missed": len(usable) - len(matched),
        "capture_rate": round(fully_captured / len(usable), 3) if usable else None,
        "false_clips": false_clips,
        "clips_missing_address": sum(m < 0 for m in start_margin),
        "clips_missing_finish": sum(m < 0 for m in end_margin),
        "start_margin_ms": _spread(start_margin),
        "end_margin_ms": _spread(end_margin),
        "event_error_ms": {name: _spread(v) for name, v in sorted(event_errors.items())},
        "session_kept_share": round(kept_ms / duration, 4) if duration else None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("labels")
    parser.add_argument("result")
    args = parser.parse_args()
    with open(args.labels) as labels, open(args.result) as result:
        print(json.dumps(evaluate(json.load(labels), json.load(result)), indent=2))


if __name__ == "__main__":
    main()
