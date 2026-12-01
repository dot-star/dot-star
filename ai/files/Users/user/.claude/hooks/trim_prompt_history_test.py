#!/usr/bin/env python3
"""Tests for trim_prompt_history: which entries survive the cap."""

import tempfile
import unittest
from pathlib import Path

from trim_prompt_history import trim_history


def make_entries(count: int) -> list[str]:
    """
    Returns placeholder history lines, oldest first.

    :param count: Number of lines to build.
    :return: JSON Lines entries, each ending in a newline.
    """
    entries: list[str] = []
    for index in range(count):
        entries.append(f'{{"display":"prompt {index}"}}\n')
    return entries


class TrimHistoryTest(unittest.TestCase):
    """Test the `trim_history` function."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.history_file = Path(temp_dir.name) / "history.jsonl"

    def test_keeps_the_newest_entries_when_over_the_cap(self) -> None:
        """Ensure trim_history keeps only the last entries when the file exceeds the cap."""
        entries = make_entries(count=5)
        self.history_file.write_text("".join(entries), encoding="utf-8")

        dropped = trim_history(history_file=self.history_file, max_entries=2)

        self.assertEqual(dropped, 3)
        self.assertEqual(self.history_file.read_text(encoding="utf-8"), "".join(entries[-2:]))

    def test_leaves_the_file_alone_when_within_the_cap(self) -> None:
        """Ensure trim_history leaves the file unchanged when it holds no more than the cap."""
        contents = "".join(make_entries(count=2))
        self.history_file.write_text(contents, encoding="utf-8")

        dropped = trim_history(history_file=self.history_file, max_entries=2)

        self.assertEqual(dropped, 0)
        self.assertEqual(self.history_file.read_text(encoding="utf-8"), contents)

    def test_keeps_the_file_permissions_when_trimming(self) -> None:
        """Ensure trim_history keeps the owner-only mode when it rewrites the file."""
        self.history_file.write_text("".join(make_entries(count=3)), encoding="utf-8")
        self.history_file.chmod(0o600)

        trim_history(history_file=self.history_file, max_entries=1)

        self.assertEqual(self.history_file.stat().st_mode & 0o777, 0o600)

    def test_returns_zero_when_the_file_is_missing(self) -> None:
        """Ensure trim_history returns 0 without creating the file when it doesn't exist."""
        dropped = trim_history(history_file=self.history_file, max_entries=2)

        self.assertEqual(dropped, 0)
        self.assertFalse(self.history_file.exists())


if __name__ == "__main__":
    unittest.main()
