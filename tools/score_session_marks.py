"""Scores a device run against the owner's blind whole-session marks (tools/mark_session.html).

Each mark is the impact time of one complete swing. A device swing matches a mark when its impact is within
--tol ms (default 1000); matching is one-to-one, nearest first. Reports captured and missed swings by kind, and
device clips that match no mark (not a swing, or a swing the owner didn't mark).

    python tools/score_session_marks.py marks.json outputs/johnnydtl29/swings.json outputs/johnnydtl29/x_ipad/swings.json
"""
import argparse, json
from pathlib import Path


def impacts(path):
    m = json.loads(Path(path).read_text())
    swings = m["data"]["swings"] if "data" in m else m["swings"]
    return [(s.get("swing_id"), s["events"]["impact"]["t_ms"], bool(s.get("x_short_finish"))) for s in swings]


def match(marks, dev, tol):
    pairs = sorted((abs(m["t_ms"] - d[1]), i, j) for i, m in enumerate(marks) for j, d in enumerate(dev) if abs(m["t_ms"] - d[1]) <= tol)
    used_m, used_d, out = set(), set(), {}
    for _, i, j in pairs:
        if i not in used_m and j not in used_d:
            used_m.add(i); used_d.add(j); out[i] = j
    return out


def report(marks, dev, tol):
    got = match(marks, dev, tol)
    lines = []
    for kind in ("swing", "practice", "unsure"):
        idx = [i for i, m in enumerate(marks) if m["kind"] == kind]
        if idx:
            n = sum(i in got for i in idx)
            lines.append(f"  {kind}: {n} of {len(idx)} captured ({100 * n / len(idx):.0f}%)")
    missed = [marks[i]["t_ms"] for i, m in enumerate(marks) if i not in got and m["kind"] != "unsure"]
    extra = [d for j, d in enumerate(dev) if j not in got.values()]
    errs = sorted(dev[j][1] - marks[i]["t_ms"] for i, j in got.items())
    lines.append(f"  missed (not unsure): {len(missed)} at " + ", ".join(f"{t // 60000}:{t / 1000 % 60:04.1f}" for t in missed))
    lines.append(f"  device clips with no mark: {len(extra)} of {len(dev)} ({sum(e[2] for e in extra)} short-finish): " + ", ".join(f"{e[0]}" for e in extra))
    if errs:
        lines.append(f"  impact, device minus mark: median {errs[len(errs) // 2]} ms")
    return lines


def demo():
    marks = [{"t_ms": 1000, "kind": "swing"}, {"t_ms": 5000, "kind": "practice"}, {"t_ms": 9000, "kind": "swing"}, {"t_ms": 20000, "kind": "unsure"}]
    dev = [("a", 1100, False), ("b", 5900, True), ("c", 9050, False), ("d", 15000, False)]
    assert match(marks, dev, 1000) == {0: 0, 1: 1, 2: 2}
    r = report(marks, dev, 1000)
    assert "swing: 2 of 2" in r[0] and "practice: 1 of 1" in r[1] and "missed (not unsure): 0" in r[3] and "1 of 4" in r[4], r


if __name__ == "__main__":
    demo()
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("marks")
    p.add_argument("runs", nargs="+", help="swings.json manifests (outputs/...) or device swings.json files")
    p.add_argument("--tol", type=int, default=1000)
    a = p.parse_args()
    marks = sorted(json.loads(Path(a.marks).read_text())["marks"], key=lambda m: m["t_ms"])
    print(f"{a.marks}: {len(marks)} marks, tolerance ±{a.tol} ms")
    for run in a.runs:
        print(run)
        print("\n".join(report(marks, impacts(run), a.tol)))
