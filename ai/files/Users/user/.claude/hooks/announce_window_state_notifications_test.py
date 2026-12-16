#!/usr/bin/env python3
"""
Tests for announce_window_state_notifications: when a withdraw clears the session's notified marker.

Stands in for the `hs` client call, so the suite never reaches Hammerspoon.
"""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock
from unittest.mock import patch

import announce_window_state_models
import announce_window_state_notifications
from announce_window_state_models import Session

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"


class WithdrawNotificationTest(unittest.TestCase):
    """Test the `withdraw_notification` function."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)

        for patcher in [
            patch.object(announce_window_state_models, "STATE_DIR", Path(state_dir.name)),
            patch.object(announce_window_state_notifications, "log"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

        self.session = Session(id=SESSION_ID)
        self.session.notified_file.write_text("")
        self.session.window_file.write_text("12345 com.example.terminal\n")

    @patch.object(announce_window_state_notifications, "run_hammerspoon")
    def test_clears_the_marker_once_hammerspoon_withdraws(
        self,
        mock_run_hammerspoon: MagicMock,
    ) -> None:
        """Ensure withdraw_notification drops the marker when Hammerspoon answers."""
        mock_run_hammerspoon.return_value = "notification withdrawn for window 12345"
        announce_window_state_notifications.withdraw_notification(session=self.session)
        self.assertFalse(self.session.notified_file.exists())

    @patch.object(announce_window_state_notifications, "run_hammerspoon")
    def test_keeps_the_marker_when_hammerspoon_never_answers(
        self,
        mock_run_hammerspoon: MagicMock,
    ) -> None:
        """Ensure withdraw_notification keeps the marker so the next state change retries a withdraw Hammerspoon missed."""
        mock_run_hammerspoon.return_value = None
        announce_window_state_notifications.withdraw_notification(session=self.session)
        self.assertTrue(self.session.notified_file.exists())

    @patch.object(announce_window_state_notifications, "run_hammerspoon")
    def test_clears_the_marker_without_a_window_record(
        self,
        mock_run_hammerspoon: MagicMock,
    ) -> None:
        """Ensure withdraw_notification drops the marker when no window is on file to withdraw from."""
        self.session.window_file.unlink()
        announce_window_state_notifications.withdraw_notification(session=self.session)
        self.assertFalse(self.session.notified_file.exists())
        mock_run_hammerspoon.assert_not_called()


if __name__ == "__main__":
    unittest.main()
