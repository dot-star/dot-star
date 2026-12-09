#!/usr/bin/env python3
"""
Tests for announce_window_state_windows: which window a session records at launch under Ghostty.

Stands in for the tty lookup, Ghostty's AppleScript and the window server, so
the suite never relabels a live tab or reads the live window list.
"""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock
from unittest.mock import call
from unittest.mock import patch

import announce_window_state_models
import announce_window_state_windows
from announce_window_state_models import Session
from announce_window_state_windows import capture_window_id

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"


class CaptureWindowIdGhosttyTest(unittest.TestCase):
    """Test the `capture_window_id` function under Ghostty."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        patcher = patch.object(announce_window_state_models, "STATE_DIR", Path(state_dir.name))
        patcher.start()
        self.addCleanup(patcher.stop)
        self.session = Session(id=SESSION_ID)

    @patch.object(announce_window_state_windows, "log")
    @patch.object(announce_window_state_windows, "window_numbers_titled")
    @patch.object(announce_window_state_windows, "label_ghostty_tab_for_tty")
    @patch.object(announce_window_state_windows, "controlling_tty")
    @patch.object(announce_window_state_windows, "IN_GHOSTTY", True)
    @patch.object(announce_window_state_windows, "IN_TERMINAL_APP", False)
    def test_records_the_window_showing_the_tab_label(
        self,
        mock_controlling_tty: MagicMock,
        mock_label_ghostty_tab_for_tty: MagicMock,
        mock_window_numbers_titled: MagicMock,
        mock_log: MagicMock,
    ) -> None:
        """Ensure capture_window_id records the window the window server finds by the tab label, then clears it."""
        mock_controlling_tty.return_value = "/dev/ttys003"
        mock_label_ghostty_tab_for_tty.return_value = True
        mock_window_numbers_titled.return_value = [1234]
        capture_window_id(session=self.session)
        self.assertEqual(self.session.window_file.read_text(), "1234 com.mitchellh.ghostty")
        self.assertEqual(
            mock_label_ghostty_tab_for_tty.call_args_list,
            [
                call(tty="/dev/ttys003", label=f"claude-window-{SESSION_ID}", log=mock_log),
                call(tty="/dev/ttys003", label="", log=mock_log),
            ],
        )

    @patch.object(announce_window_state_windows, "log")
    @patch.object(announce_window_state_windows, "window_numbers_titled")
    @patch.object(announce_window_state_windows, "label_ghostty_tab_for_tty")
    @patch.object(announce_window_state_windows, "controlling_tty")
    @patch.object(announce_window_state_windows, "IN_GHOSTTY", True)
    @patch.object(announce_window_state_windows, "IN_TERMINAL_APP", False)
    @patch.object(announce_window_state_windows, "LABEL_WAIT_SECONDS", 0)
    def test_records_nothing_when_no_window_shows_the_label(
        self,
        mock_controlling_tty: MagicMock,
        mock_label_ghostty_tab_for_tty: MagicMock,
        mock_window_numbers_titled: MagicMock,
        mock_log: MagicMock,
    ) -> None:
        """Ensure capture_window_id writes no record but still clears the label when no window shows it."""
        mock_controlling_tty.return_value = "/dev/ttys003"
        mock_label_ghostty_tab_for_tty.return_value = True
        mock_window_numbers_titled.return_value = []
        capture_window_id(session=self.session)
        self.assertFalse(self.session.window_file.exists())
        mock_label_ghostty_tab_for_tty.assert_called_with(tty="/dev/ttys003", label="", log=mock_log)

    @patch.object(announce_window_state_windows, "log")
    @patch.object(announce_window_state_windows, "window_numbers_titled")
    @patch.object(announce_window_state_windows, "label_ghostty_tab_for_tty")
    @patch.object(announce_window_state_windows, "controlling_tty")
    @patch.object(announce_window_state_windows, "IN_GHOSTTY", True)
    @patch.object(announce_window_state_windows, "IN_TERMINAL_APP", False)
    def test_clears_the_label_when_the_lookup_raises(
        self,
        mock_controlling_tty: MagicMock,
        mock_label_ghostty_tab_for_tty: MagicMock,
        mock_window_numbers_titled: MagicMock,
        mock_log: MagicMock,
    ) -> None:
        """Ensure capture_window_id clears the tab label even when the window lookup raises."""
        mock_controlling_tty.return_value = "/dev/ttys003"
        mock_label_ghostty_tab_for_tty.return_value = True
        mock_window_numbers_titled.side_effect = KeyboardInterrupt
        with self.assertRaises(KeyboardInterrupt):
            capture_window_id(session=self.session)
        mock_label_ghostty_tab_for_tty.assert_called_with(tty="/dev/ttys003", label="", log=mock_log)

    @patch.object(announce_window_state_windows, "log")
    @patch.object(announce_window_state_windows, "window_numbers_titled")
    @patch.object(announce_window_state_windows, "label_ghostty_tab_for_tty")
    @patch.object(announce_window_state_windows, "controlling_tty")
    @patch.object(announce_window_state_windows, "IN_GHOSTTY", True)
    @patch.object(announce_window_state_windows, "IN_TERMINAL_APP", False)
    def test_skips_the_lookup_when_no_tab_holds_the_tty(
        self,
        mock_controlling_tty: MagicMock,
        mock_label_ghostty_tab_for_tty: MagicMock,
        mock_window_numbers_titled: MagicMock,
        mock_log: MagicMock,
    ) -> None:
        """Ensure capture_window_id records nothing and never reads the window list when no tab holds the tty."""
        mock_controlling_tty.return_value = "/dev/ttys003"
        mock_label_ghostty_tab_for_tty.return_value = False
        capture_window_id(session=self.session)
        self.assertFalse(self.session.window_file.exists())
        mock_window_numbers_titled.assert_not_called()
        mock_log.assert_called_once_with(
            f"no Ghostty window found by tty at launch; cannot record one for session {SESSION_ID}",
        )

    @patch.object(announce_window_state_windows.time, "sleep")
    @patch.object(announce_window_state_windows, "log")
    @patch.object(announce_window_state_windows, "window_numbers_titled")
    @patch.object(announce_window_state_windows, "label_ghostty_tab_for_tty")
    @patch.object(announce_window_state_windows, "controlling_tty")
    @patch.object(announce_window_state_windows, "IN_GHOSTTY", True)
    @patch.object(announce_window_state_windows, "IN_TERMINAL_APP", False)
    def test_records_the_window_once_ghostty_retitles_it(
        self,
        mock_controlling_tty: MagicMock,
        mock_label_ghostty_tab_for_tty: MagicMock,
        mock_window_numbers_titled: MagicMock,
        mock_log: MagicMock,
        mock_sleep: MagicMock,
    ) -> None:
        """Ensure capture_window_id keeps polling until the label shows in a window title."""
        mock_controlling_tty.return_value = "/dev/ttys003"
        mock_label_ghostty_tab_for_tty.return_value = True
        mock_window_numbers_titled.side_effect = [
            [],
            [5678],
        ]
        capture_window_id(session=self.session)
        self.assertEqual(self.session.window_file.read_text(), "5678 com.mitchellh.ghostty")
        mock_sleep.assert_called_once_with(announce_window_state_windows.LABEL_POLL_SECONDS)
        mock_log.assert_called_once_with(f"captured window 5678 com.mitchellh.ghostty for session {SESSION_ID}")


if __name__ == "__main__":
    unittest.main()
