#!/usr/bin/env python3
"""Run with: python3 tools/test_extract_pose.py"""
import argparse
import unittest
from types import SimpleNamespace

from extract_pose import parse_roi, row_for


def pose(wrist_visibility=0.9, torso_visibility=0.9):
    points = [SimpleNamespace(x=0.5, y=0.5, visibility=torso_visibility) for _ in range(33)]
    points[15] = SimpleNamespace(x=0.5, y=0.5, visibility=wrist_visibility)
    points[16] = SimpleNamespace(x=0.5, y=0.5, visibility=wrist_visibility)
    return points


class RowTest(unittest.TestCase):
    def test_hidden_wrists_keep_the_frame(self):
        row = row_for(10, pose(wrist_visibility=0.1), 100, 100)
        self.assertEqual(row[:3], [10, 50.0, 50.0])

    def test_low_confidence_torso_blanks_the_frame(self):
        self.assertEqual(row_for(10, pose(torso_visibility=0.1), 100, 100), [10] + [""] * 12)

    def test_no_pose_blanks_the_frame(self):
        self.assertEqual(row_for(10, None, 100, 100), [10] + [""] * 12)

    def test_crop_coordinates_map_back_to_the_full_frame(self):
        row = row_for(10, pose(), 1000, 1000, roi=(0.2, 0.4, 0.5, 0.5))
        self.assertEqual(row[1:3], [450.0, 650.0])

    def test_roi_outside_the_frame_is_refused(self):
        self.assertEqual(parse_roi("0,0,0.6,1"), (0.0, 0.0, 0.6, 1.0))
        with self.assertRaises(argparse.ArgumentTypeError):
            parse_roi("0.5,0,0.6,1")


if __name__ == "__main__":
    unittest.main()
