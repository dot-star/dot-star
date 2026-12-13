#!/usr/bin/env python3
"""Tests for render_word_diff_by_line_pairs: which lines pair and which words get colored."""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from render_word_diff_by_line_pairs import RESET
from render_word_diff_by_line_pairs import background
from render_word_diff_by_line_pairs import pair_lines
from render_word_diff_by_line_pairs import render_diff
from render_word_diff_by_line_pairs import render_pair

OLD = "<old>"
NEW = "<new>"


class BackgroundTest(unittest.TestCase):
    """Test the `background` function."""

    def test_hex_color_becomes_truecolor_background(self) -> None:
        """Ensure background returns the 24-bit background escape for a hex color."""
        self.assertEqual(background(hex_color="#800000"), "\033[48;2;128;0;0m")


class PairLinesTest(unittest.TestCase):
    """Test the `pair_lines` function."""

    def test_equal_blocks_pair_in_order(self) -> None:
        """Ensure pair_lines pairs each removed line with its edited added line."""
        rows = pair_lines(removed=["a = 1", "b = 2"], added=["a = 10", "b = 20"])
        self.assertEqual(rows, [("a = 1", "a = 10"), ("b = 2", "b = 20")])

    def test_dropped_line_stays_alone_while_rest_pair(self) -> None:
        """Ensure pair_lines leaves a dropped line unpaired when the lines after it renumber."""
        removed = [
            "2. Run the full test suite locally before tagging.",
            "3. Bump the version number in the manifest.",
            "4. Push the release branch for review.",
        ]
        added = [
            "2. Bump the version number in the manifest.",
            "3. Push the release branch for review.",
        ]
        rows = pair_lines(removed=removed, added=added)
        self.assertEqual(
            rows,
            [
                (removed[0], None),
                (removed[1], added[0]),
                (removed[2], added[1]),
            ],
        )

    def test_unrelated_lines_stay_whole(self) -> None:
        """Ensure pair_lines pairs nothing when the removed and added lines share too little."""
        rows = pair_lines(removed=["alpha beta gamma"], added=["x = compute(y)"])
        self.assertEqual(rows, [("alpha beta gamma", None), (None, "x = compute(y)")])


class RenderPairTest(unittest.TestCase):
    """Test the `render_pair` function."""

    def test_only_changed_word_gets_colored(self) -> None:
        """Ensure render_pair colors the replaced word and leaves the rest plain."""
        line = render_pair(old="call foo now", new="call bar now", old_color=OLD, new_color=NEW)
        self.assertEqual(line, f"call {OLD}foo{RESET}{NEW}bar{RESET} now")


class RenderDiffTest(unittest.TestCase):
    """Test the `render_diff` function."""

    def test_removed_line_keeps_its_own_line(self) -> None:
        """Ensure render_diff shows a wholly removed line on its own line instead of gluing it on."""
        diff_lines = [
            "@@ -1,3 +1,2 @@",
            " else",
            '-    target="${@}"',
            '-    command file "${target}"',
            '+    command file "$@"',
            " fi",
        ]
        output = render_diff(diff_lines=diff_lines, old_color=OLD, new_color=NEW)
        self.assertEqual(
            output[1:],
            [
                "else",
                f'{OLD}    target="${{@}}"{RESET}',
                f'    command file "${OLD}{{target}}{RESET}{NEW}@{RESET}"',
                "fi",
            ],
        )

    def test_separate_blocks_render_separately(self) -> None:
        """Ensure render_diff starts a new block when a removed line follows added ones."""
        diff_lines = [
            "@@ -1,3 +1,3 @@",
            "-one",
            "+uno",
            " two",
            "-three",
            "+tres",
        ]
        output = render_diff(diff_lines=diff_lines, old_color=OLD, new_color=NEW)
        self.assertEqual(
            output[1:],
            [
                f"{OLD}one{RESET}",
                f"{NEW}uno{RESET}",
                "two",
                f"{OLD}three{RESET}",
                f"{NEW}tres{RESET}",
            ],
        )

    def test_headers_get_colored_and_leave_hunk_mode(self) -> None:
        """Ensure render_diff colors file headers and never reads their dashes as removed lines."""
        diff_lines = [
            "diff --git a/f b/f",
            "--- a/f",
            "+++ b/f",
            "@@ -1 +1 @@",
        ]
        output = render_diff(diff_lines=diff_lines, old_color=OLD, new_color=NEW)
        self.assertEqual(
            output,
            [
                f"\033[34mdiff --git a/f b/f{RESET}",
                f"\033[34m--- a/f{RESET}",
                f"\033[34m+++ b/f{RESET}",
                f"\033[36m@@ -1 +1 @@{RESET}",
            ],
        )


if __name__ == "__main__":
    unittest.main()
