#!/usr/bin/env python3
"""Run with: python3 tools/test_evaluate.py"""
import unittest

from evaluate import evaluate


def label(address, finish, **extra):
    return {"events_ms": {"address": address, "impact": address + 1200, "finish": finish}, **extra}


def detection(start, end, **events):
    return {"start_ms": start, "end_ms": end, "events_ms": events}


class EvaluateTest(unittest.TestCase):
    def run_eval(self, labels, detections, duration=100_000):
        return evaluate({"video": "a.mp4", "duration_ms": duration, "swings": labels}, {"swings": detections})

    def test_perfect_match(self):
        m = self.run_eval([label(1000, 3000)], [detection(800, 3200, impact=2200)])
        self.assertEqual((m["captured"], m["missed"], m["false_clips"]), (1, 0, 0))
        self.assertEqual(m["start_margin_ms"]["median"], 200)
        self.assertEqual(m["end_margin_ms"]["median"], 200)
        self.assertEqual(m["event_error_ms"]["impact"]["median"], 0)

    def test_missed_and_false_clips_are_counted(self):
        m = self.run_eval([label(1000, 3000), label(10_000, 12_000)], [detection(800, 3200), detection(50_000, 52_000)])
        self.assertEqual((m["captured"], m["missed"], m["false_clips"]), (1, 1, 1))
        self.assertEqual(m["capture_rate"], 0.5)

    def test_one_clip_cannot_claim_two_swings(self):
        m = self.run_eval([label(1000, 3000), label(3500, 5500)], [detection(800, 5700)])
        self.assertEqual((m["captured"], m["missed"]), (1, 1))

    def test_two_clips_on_one_swing_leaves_a_false_clip(self):
        m = self.run_eval([label(1000, 5000)], [detection(800, 2500), detection(2600, 5200)])
        self.assertEqual((m["captured"], m["partial"], m["false_clips"]), (0, 1, 1))

    def test_clip_with_only_the_follow_through_is_not_a_capture(self):
        m = self.run_eval([label(1000, 3000)], [detection(2500, 3200)])
        self.assertEqual((m["captured"], m["partial"], m["missed"]), (0, 1, 0))
        self.assertEqual(m["capture_rate"], 0.0)

    def test_clip_starting_late_is_flagged(self):
        m = self.run_eval([label(1000, 3000)], [detection(1100, 2900)])
        self.assertEqual(m["clips_missing_address"], 1)
        self.assertEqual(m["clips_missing_finish"], 1)
        self.assertEqual(m["start_margin_ms"]["median"], -100)

    def test_unusable_swings_are_not_scored(self):
        m = self.run_eval([label(1000, 3000, usable=False)], [detection(800, 3200)])
        self.assertEqual((m["swings_labelled"], m["captured"], m["false_clips"]), (0, 0, 0))
        self.assertIsNone(m["capture_rate"])

    def test_unusable_swing_without_edges_does_not_crash(self):
        m = self.run_eval([{"usable": False, "events_ms": {}}], [detection(800, 3200)])
        self.assertEqual(m["false_clips"], 1)

    def test_left_out_events_are_not_scored(self):
        m = self.run_eval([label(1000, 3000)], [detection(800, 3200)])
        self.assertEqual(m["event_error_ms"], {})

    def test_share_of_session_kept(self):
        m = self.run_eval([label(1000, 3000)], [detection(0, 5000)], duration=100_000)
        self.assertEqual(m["session_kept_share"], 0.05)


if __name__ == "__main__":
    unittest.main()
