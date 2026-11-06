#!/usr/bin/env python3
"""Run with: python3 tools/test_mock_server.py"""
import os
import unittest

from mock_server import target_path


class TargetPathTest(unittest.TestCase):
    def test_good_name_splits_into_session_and_file(self):
        self.assertEqual(
            target_path("out", "/v1/upload/s1-2__swing_001.mp4"),
            os.path.join("out", "s1-2", "swing_001.mp4"),
        )

    def test_names_that_could_escape_the_folder_are_refused(self):
        for bad in ("/x/..__passwd", "/x/s1__..", "/x/s1__a..b", "/x/noseparator", "/x/s1__", "/x/s 1__a.mp4", "/x/s1__a/b"):
            if bad == "/x/s1__a/b":  # only the last path part counts, and "b" has no session
                self.assertIsNone(target_path("out", bad))
            else:
                self.assertIsNone(target_path("out", bad), bad)


if __name__ == "__main__":
    unittest.main()
