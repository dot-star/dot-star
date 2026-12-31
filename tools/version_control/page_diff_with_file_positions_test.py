#!/usr/bin/env python3
"""Tests for page_diff_with_file_positions: which rows get numbered and how far each count runs."""

import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from page_diff_with_file_positions import file_position
from page_diff_with_file_positions import number_files

BLUE = "\x1b[34m"
RESET = "\x1b[0m"
YELLOW = "\x1b[33m"
SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "page_diff_with_file_positions.py")


def heading(path: str) -> str:
    """Returns the row delta opens a changed file with."""
    return f"{BLUE}Δ {path}{RESET}\n"


def hunk(place: str) -> str:
    """Returns the row delta opens a hunk with."""
    return f"{BLUE}•{RESET} {place}:\n"


class FilePositionTest(unittest.TestCase):
    """Test the `file_position` function."""

    def test_first_file_points_down(self) -> None:
        """Ensure file_position blanks the up arrow on the first file."""
        self.assertEqual(file_position(number=1, total=3), "  1 of 3 ↓")

    def test_middle_file_points_both_ways(self) -> None:
        """Ensure file_position shows both arrows between two files."""
        self.assertEqual(file_position(number=2, total=3), "↑ 2 of 3 ↓")

    def test_last_file_points_up(self) -> None:
        """Ensure file_position blanks the down arrow on the last file."""
        self.assertEqual(file_position(number=3, total=3), "↑ 3 of 3  ")

    def test_number_pads_to_total(self) -> None:
        """Ensure file_position keeps one width when the total has more digits."""
        self.assertEqual(file_position(number=2, total=10), "↑  2 of 10 ↓")


class NumberFilesTest(unittest.TestCase):
    """Test the `number_files` function."""

    def test_every_hunk_carries_its_file(self) -> None:
        """Ensure number_files gives two hunks of one file the same number."""
        lines = [heading("bar"), hunk("bar:1"), hunk("bar:9"), heading("foo"), hunk("foo:1")]
        self.assertEqual(
            list(number_files(lines=lines)),
            [
                heading("bar"),
                hunk("  1 of 2 ↓ bar:1"),
                hunk("  1 of 2 ↓ bar:9"),
                heading("foo"),
                hunk("↑ 2 of 2   foo:1"),
            ],
        )

    def test_lone_file_stays_as_is(self) -> None:
        """Ensure number_files leaves the header alone when the diff holds one file."""
        lines = [heading("foo"), hunk("foo:1")]
        self.assertEqual(list(number_files(lines=lines)), lines)

    def test_word_diff_heading_is_numbered(self) -> None:
        """Ensure number_files numbers git's own file heading in a word diff."""
        lines = [f"{BLUE}diff --git a/bar b/bar{RESET}\n", f"{BLUE}diff --git a/foo b/foo{RESET}\n"]
        self.assertEqual(
            list(number_files(lines=lines)),
            [
                f"{BLUE}diff --git   1 of 2 ↓ a/bar b/bar{RESET}\n",
                f"{BLUE}diff --git ↑ 2 of 2   a/foo b/foo{RESET}\n",
            ],
        )

    def test_uncolored_lookalikes_stay_as_is(self) -> None:
        """Ensure number_files skips message text that reads like a header."""
        lines = ["• foo\n", "added: bar\n", "diff --git a/foo b/foo\n"]
        self.assertEqual(list(number_files(lines=lines)), lines)

    def test_count_restarts_per_commit(self) -> None:
        """Ensure number_files counts each commit's files on their own."""
        commit = f"{YELLOW}commit 1234567{RESET}\n"
        lines = [commit, heading("bar"), hunk("bar:1"), commit, heading("foo"), hunk("foo:1")]
        self.assertEqual(list(number_files(lines=lines)), lines)

    def test_log_streams(self) -> None:
        """Ensure number_files yields a log line before reading the next one."""
        lines = iter(["first\n", "second\n"])
        self.assertEqual(next(number_files(lines=lines)), "first\n")
        self.assertEqual(next(lines), "second\n")


class MainTest(unittest.TestCase):
    """Test the `main` function."""

    def test_odd_bytes_pass_through(self) -> None:
        """Ensure main hands the pager carriage returns and non-UTF-8 bytes untouched."""
        content = b"caf\xe9\r\nlast line"
        result = subprocess.run(args=[sys.executable, SCRIPT, "cat"], input=content, capture_output=True, check=True)
        self.assertEqual(result.stdout, content)

    def test_early_quit_is_quiet(self) -> None:
        """Ensure main keeps the pager's exit code and prints nothing when the pager quits early."""
        command = [sys.executable, SCRIPT, "sh", "-c", "exit 3"]
        result = subprocess.run(args=command, input=b"foo\n" * 100000, capture_output=True, check=False)
        self.assertEqual(result.returncode, 3)
        self.assertEqual(result.stderr, b"")


if __name__ == "__main__":
    unittest.main()
