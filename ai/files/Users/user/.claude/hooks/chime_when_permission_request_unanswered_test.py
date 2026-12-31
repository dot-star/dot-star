#!/usr/bin/env python3
"""
Tests for chime_when_permission_request_unanswered: chimes follow the timing in use and stop once answered.

Runs the real prompt records in a temporary folder and stands in for the wait
and the sound, so the suite is quick and silent.
"""

import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import MagicMock
from unittest.mock import patch

import announce_window_state_models
import announce_window_state_records
import chime_when_permission_request_unanswered
import chime_when_waiting_on_user_by_urgency
import set_blocked_chime_timing
from announce_window_state_models import Session
from announce_window_state_records import record_tool_finished
from chime_when_waiting_on_user_by_urgency import BLOCKED_CHIME
from set_blocked_chime_timing import write_timing

SESSION = Session(id="12345678-90ab-cdef-1234-567890abcdef")
REQUEST = {
    "session_id": SESSION.id,
    "tool_name": "Bash",
}
NOTIFICATION = {
    "notification_type": "permission_prompt",
    "session_id": SESSION.id,
}


class PermissionChimeTest(unittest.TestCase):
    """Test the chimes a permission prompt sets off, from its request to its notification."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        path = Path(state_dir.name)
        self.play = MagicMock()
        self.wait = MagicMock()
        for patcher in [
            patch.object(announce_window_state_models, "STATE_DIR", path),
            patch.object(announce_window_state_records, "STATE_DIR", path),
            patch.object(announce_window_state_records, "flag_attention"),
            patch.object(announce_window_state_records, "withdraw_notification"),
            patch.object(set_blocked_chime_timing, "TIMING_FILE", path / "timing"),
            patch.object(chime_when_permission_request_unanswered.time, "sleep", self.wait),
            patch.object(chime_when_permission_request_unanswered, "play_chime", self.play),
            patch.object(chime_when_waiting_on_user_by_urgency, "play_chime", self.play),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def answer(
        self,
        *_: object,
        **__: object,
    ) -> None:
        """Answers the prompt; takes and ignores arguments so it can stand in for the wait or the chime."""
        record_tool_finished(session=SESSION, event=REQUEST)

    def request(self) -> None:
        """Runs the PermissionRequest hook on `REQUEST`."""
        with patch.object(sys, "stdin", io.StringIO(json.dumps(REQUEST))):
            chime_when_permission_request_unanswered.main()

    def notify(
        self,
        event: dict[str, Any],
    ) -> None:
        """
        Runs the Notification hook's chime.

        :param event: Notification payload (e.g. `NOTIFICATION`).
        """
        with patch.object(sys, "stdin", io.StringIO(json.dumps(event))):
            chime_when_waiting_on_user_by_urgency.main()

    def test_default_timing(self) -> None:
        """Ensure main chimes twice when the prompt stays open and no timing is set."""
        self.request()
        self.assertEqual(self.play.call_count, 2)

    def test_once(self) -> None:
        """Ensure main chimes a single time when the timing is once."""
        write_timing(timing="once")
        self.request()
        self.play.assert_called_once_with(chime=BLOCKED_CHIME)

    def test_immediate(self) -> None:
        """Ensure main chimes without waiting when the timing is immediate."""
        write_timing(timing="immediate")
        self.request()
        self.wait.assert_called_once_with(0)
        self.play.assert_called_once_with(chime=BLOCKED_CHIME)

    def test_unknown_timing(self) -> None:
        """Ensure main falls back to the default when the saved timing is unknown."""
        write_timing(timing="sometimes")
        self.request()
        self.assertEqual(self.play.call_count, 2)

    def test_answered_before_first_chime(self) -> None:
        """Ensure main stays quiet when the prompt is answered during the first wait."""
        self.wait.side_effect = self.answer
        self.request()
        self.play.assert_not_called()

    def test_answered_before_repeat(self) -> None:
        """Ensure main skips the repeat when the prompt is answered after the first chime."""
        self.play.side_effect = self.answer
        self.request()
        self.play.assert_called_once_with(chime=BLOCKED_CHIME)

    def test_notification_after_request(self) -> None:
        """Ensure the notification stays quiet when the request hook handles the prompt."""
        self.request()
        self.play.reset_mock()
        self.notify(event=NOTIFICATION)
        self.play.assert_not_called()

    def test_notification_without_request(self) -> None:
        """Ensure the notification chimes when no request hook handles the prompt."""
        self.notify(event=NOTIFICATION)
        self.play.assert_called_once_with(chime=BLOCKED_CHIME)


if __name__ == "__main__":
    unittest.main()
