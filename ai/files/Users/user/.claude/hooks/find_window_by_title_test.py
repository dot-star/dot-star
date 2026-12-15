#!/usr/bin/env python3
"""
Tests for find_window_by_title: reading window titles off the macOS window server.

Reads the live window list without changing anything, so the suite exercises the
real CoreGraphics calls rather than a stand-in.
"""

import sys
import unittest
import uuid

from find_window_by_title import window_numbers_titled


@unittest.skipUnless(sys.platform == "darwin", "reads the macOS window server")
class WindowNumbersTitledTest(unittest.TestCase):
    """Test the `window_numbers_titled` function."""

    def test_returns_nothing_for_a_label_no_window_shows(self) -> None:
        """Ensure window_numbers_titled returns an empty list when no window title holds the label."""
        label = f"no-window-shows-{uuid.uuid4()}"
        self.assertEqual(window_numbers_titled(label=label), [])


if __name__ == "__main__":
    unittest.main()
