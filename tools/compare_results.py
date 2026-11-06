#!/usr/bin/env python3
"""Compare two result files. Strict mode checks that two copies of the swing rule agree exactly;
otherwise swings are matched by impact time, for comparing different pose models or devices."""
import json
import statistics
import sys


def load(path):
    with open(path) as f:
        return json.load(f)["swings"]


def strict(a, b):
    """Field-by-field differences between two lists of swings; floats may differ only by rounding."""
    out = [f"swing count {len(a)} vs {len(b)}"] if len(a) != len(b) else []
    for x, y in zip(a, b):
        for key in sorted(set(x) | set(y)):
            u, v = x.get(key), y.get(key)
            same = (abs(u - v) <= 0.001) if isinstance(u, (int, float)) and isinstance(v, (int, float)) else u == v
            if not same:
                out.append(f"swing {x['swing_id']} {key}: {u} vs {v}")
    return out


def match(a, b, within_ms=500, until_ms=None):
    """Pairs swings whose impacts are close; each swing is used once."""
    impacts = lambda swings: sorted(s["events_ms"]["impact"] for s in swings if until_ms is None or s["events_ms"]["impact"] < until_ms)
    left, right = impacts(a), impacts(b)
    pairs, used = [], set()
    for t in left:
        options = [(abs(t - r), i) for i, r in enumerate(right) if i not in used and abs(t - r) <= within_ms]
        if options:
            _, i = min(options)
            used.add(i)
            pairs.append((t, right[i]))
    only_left = [t for t in left if t not in {p[0] for p in pairs}]
    only_right = [r for i, r in enumerate(right) if i not in used]
    return pairs, only_left, only_right


def main():
    args = [x for x in sys.argv[1:] if not x.startswith("--")]
    a, b = load(args[0]), load(args[1])
    if "--strict" in sys.argv:
        diffs = strict(a, b)
        print("\n".join(diffs) or f"identical: {len(a)} swings")
        sys.exit(1 if diffs else 0)
    until = next((int(x.split("=")[1]) for x in sys.argv if x.startswith("--until-ms=")), None)
    pairs, only_a, only_b = match(a, b, until_ms=until)
    gaps = [abs(x - y) for x, y in pairs]
    print(f"in common: {len(pairs)}, only first: {len(only_a)}, only second: {len(only_b)}")
    if gaps:
        print(f"impact gap ms: median {statistics.median(gaps)}, max {max(gaps)}")
    print("only first (s):", [round(t / 1000, 1) for t in only_a])
    print("only second (s):", [round(t / 1000, 1) for t in only_b])


def demo():
    swing = lambda i, t: {"swing_id": i, "confidence": 0.5, "events_ms": {"impact": t}}
    assert strict([swing(1, 100)], [swing(1, 100)]) == []
    assert strict([swing(1, 100)], [swing(1, 101)]) != []
    assert strict([swing(1, 100)], []) != []
    pairs, left, right = match([swing(1, 1000), swing(2, 5000)], [swing(1, 1100), swing(2, 9000)])
    assert pairs == [(1000, 1100)] and left == [5000] and right == [9000]


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        demo()
        print("ok")
    else:
        main()
