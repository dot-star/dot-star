#!/usr/bin/env python3
"""
Tests for play_chime_unless_recent: which chimes a recent one silences.

Points the stamp at a temporary folder, so the suite never touches a live session's.
"""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock
from unittest.mock import patch

import play_chime_unless_recent
from play_chime_unless_recent import DEBOUNCE_SECONDS
from play_chime_unless_recent import claim_chime


class ClaimChimeTest(unittest.TestCase):
    """Test the `claim_chime` function."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        path = Path(state_dir.name)
        for patcher in [
            patch.object(play_chime_unless_recent, "STATE_DIR", path),
            patch.object(play_chime_unless_recent, "STAMP_FILE", path / "last_chime"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_ordinary_after_ordinary(self) -> None:
        """Ensure claim_chime skips an ordinary chime when another just played."""
        self.assertTrue(claim_chime(urgent=False))
        self.assertFalse(claim_chime(urgent=False))

    def test_urgent_after_ordinary(self) -> None:
        """Ensure claim_chime plays an urgent chime when an ordinary one just played."""
        self.assertTrue(claim_chime(urgent=False))
        self.assertTrue(claim_chime(urgent=True))

    def test_urgent_after_urgent(self) -> None:
        """Ensure claim_chime skips an urgent chime when another just played."""
        self.assertTrue(claim_chime(urgent=True))
        self.assertFalse(claim_chime(urgent=True))

    def test_ordinary_after_urgent(self) -> None:
        """Ensure claim_chime skips an ordinary chime when an urgent one just played."""
        self.assertTrue(claim_chime(urgent=True))
        self.assertFalse(claim_chime(urgent=False))

    @patch("play_chime_unless_recent.time.time")
    def test_urgent_after_debounce(
        self,
        mock_time: MagicMock,
    ) -> None:
        """Ensure claim_chime plays an urgent chime when the last one is past the debounce."""
        mock_time.side_effect = [1000.0, 1000.0 + DEBOUNCE_SECONDS]
        self.assertTrue(claim_chime(urgent=True))
        self.assertTrue(claim_chime(urgent=True))


if __name__ == "__main__":
    unittest.main()
