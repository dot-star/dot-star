#!/usr/bin/env python3
"""
Tests for announce_window_state_title: the background flag that rings a waiting pane red.

Stands in for the terminal at `write_to_own_tab`, so the suite runs without a live tab.
"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import announce_window_state_models
import announce_window_state_records
import announce_window_state_title
from announce_window_state_models import Session
from announce_window_state_records import record_session_state

SESSION = Session(id="12345678-90ab-cdef-1234-567890abcdef")


class FlagAttentionTest(unittest.TestCase):
    """Test the background `record_session_state` paints as prompts open and close."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        path = Path(state_dir.name)
        self.written: list[str] = []
        for patcher in [
            mock.patch.object(announce_window_state_models, "STATE_DIR", path),
            mock.patch.object(announce_window_state_records, "STATE_DIR", path),
            mock.patch.object(announce_window_state_records, "withdraw_notification"),
            mock.patch.object(announce_window_state_title, "IN_GHOSTTY", True),
            mock.patch.object(announce_window_state_title, "write_to_own_tab", side_effect=self.written.append),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def record_states(self) -> None:
        """Runs the session through a start, a prompt and its answer."""
        for state in ["ready", "decision", "busy"]:
            record_session_state(session=SESSION, state=state)

    def test_keeps_the_session_color(self) -> None:
        """Ensure record_session_state flags and restores the session's own color when it has one."""
        SESSION.color_file.write_text(json.dumps({"background": "#101126"}))
        self.record_states()
        self.assertEqual(self.written, ["\033]11;#111126\007", "\033]11;#101126\007"])

    def test_resets_an_untinted_pane(self) -> None:
        """Ensure record_session_state flags near-black and resets to the default when the session has no color."""
        self.record_states()
        self.assertEqual(self.written, ["\033]11;#010000\007", "\033]111\007"])


if __name__ == "__main__":
    unittest.main()
