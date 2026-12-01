#!/usr/bin/env python3
"""Tests for trim_prompt_history: which entries survive the retention window."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from trim_prompt_history import DEFAULT_CLEANUP_PERIOD_DAYS
from trim_prompt_history import read_cleanup_period_days
from trim_prompt_history import trim_history

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "trim_prompt_history.py")

NOW = 1_800_000_000.0
DAY_MS = 86400 * 1000


def make_entry(age_days: float) -> str:
    """
    Returns a placeholder history line stamped `age_days` before `NOW`.

    :param age_days: How old the entry is, in days (e.g. 5).
    :return: JSON Lines entry ending in a newline.
    """
    timestamp = int(NOW * 1000 - age_days * DAY_MS)
    return json.dumps({"display": "foo", "timestamp": timestamp}) + "\n"


class TrimHistoryTest(unittest.TestCase):
    """Test the `trim_history` function."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.history_file = Path(temp_dir.name) / "history.jsonl"

    def test_drops_entries_older_than_the_window(self) -> None:
        """Ensure trim_history keeps only entries inside the window when older ones exist."""
        old = make_entry(age_days=5)
        recent = make_entry(age_days=1)
        self.history_file.write_text(old + recent, encoding="utf-8")

        dropped = trim_history(history_file=self.history_file, cleanup_period_days=3, now=NOW)

        self.assertEqual(dropped, 1)
        self.assertEqual(self.history_file.read_text(encoding="utf-8"), recent)

    def test_leaves_the_file_alone_when_nothing_is_old(self) -> None:
        """Ensure trim_history leaves the file unchanged when every entry is inside the window."""
        contents = make_entry(age_days=2) + make_entry(age_days=1)
        self.history_file.write_text(contents, encoding="utf-8")

        dropped = trim_history(history_file=self.history_file, cleanup_period_days=3, now=NOW)

        self.assertEqual(dropped, 0)
        self.assertEqual(self.history_file.read_text(encoding="utf-8"), contents)

    def test_keeps_lines_it_cannot_date(self) -> None:
        """Ensure trim_history keeps malformed and unstamped lines when trimming."""
        undatable = "not json\n" + json.dumps({"display": "bar"}) + "\n"
        self.history_file.write_text(make_entry(age_days=5) + undatable, encoding="utf-8")

        trim_history(history_file=self.history_file, cleanup_period_days=3, now=NOW)

        self.assertEqual(self.history_file.read_text(encoding="utf-8"), undatable)

    def test_keeps_the_file_permissions_when_trimming(self) -> None:
        """Ensure trim_history keeps the owner-only mode when it rewrites the file."""
        self.history_file.write_text(make_entry(age_days=5) + make_entry(age_days=1), encoding="utf-8")
        self.history_file.chmod(0o600)

        trim_history(history_file=self.history_file, cleanup_period_days=3, now=NOW)

        self.assertEqual(self.history_file.stat().st_mode & 0o777, 0o600)

    def test_returns_zero_when_the_file_is_missing(self) -> None:
        """Ensure trim_history returns 0 without creating the file when it doesn't exist."""
        dropped = trim_history(history_file=self.history_file, cleanup_period_days=3, now=NOW)

        self.assertEqual(dropped, 0)
        self.assertFalse(self.history_file.exists())


class ReadCleanupPeriodDaysTest(unittest.TestCase):
    """Test the `read_cleanup_period_days` function."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.settings_file = Path(temp_dir.name) / "settings.json"

    def test_returns_the_configured_value(self) -> None:
        """Ensure read_cleanup_period_days returns cleanupPeriodDays when settings set it."""
        self.settings_file.write_text(json.dumps({"cleanupPeriodDays": 3}), encoding="utf-8")

        self.assertEqual(read_cleanup_period_days(settings_file=self.settings_file), 3)

    def test_returns_the_default_when_unset(self) -> None:
        """Ensure read_cleanup_period_days returns the default when settings omit the key."""
        self.settings_file.write_text("{}", encoding="utf-8")

        self.assertEqual(read_cleanup_period_days(settings_file=self.settings_file), DEFAULT_CLEANUP_PERIOD_DAYS)


class MainTest(unittest.TestCase):
    """Test the hook's exit contract when run by Claude Code."""

    def test_exits_two_with_a_notice_when_settings_are_missing(self) -> None:
        """Ensure main exits 2 with a one-line notice when settings.json doesn't exist."""
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)

        result = subprocess.run(
            args=[sys.executable, HOOK_PATH],
            capture_output=True,
            check=False,
            env={**os.environ, "HOME": temp_dir.name},
            text=True,
        )

        self.assertEqual(result.returncode, 2)
        self.assertTrue(result.stderr.startswith("Prompt history not trimmed: "))
        self.assertEqual(len(result.stderr.splitlines()), 1)


if __name__ == "__main__":
    unittest.main()
