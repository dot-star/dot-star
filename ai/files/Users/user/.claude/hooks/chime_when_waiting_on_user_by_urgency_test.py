#!/usr/bin/env python3
"""
Tests for chime_when_waiting_on_user_by_urgency: which chime each notification gets.
"""

import unittest

from chime_when_waiting_on_user_by_urgency import BLOCKED_CHIME
from chime_when_waiting_on_user_by_urgency import ORDINARY_CHIME
from chime_when_waiting_on_user_by_urgency import chime_for


class ChimeForTest(unittest.TestCase):
    """Test the `chime_for` function."""

    def test_permission_prompt(self) -> None:
        """Ensure chime_for returns the blocked chime when Claude needs permission."""
        self.assertEqual(chime_for(notification_type="permission_prompt"), BLOCKED_CHIME)

    def test_elicitation(self) -> None:
        """Ensure chime_for returns the blocked chime when a server asks the user a question."""
        self.assertEqual(chime_for(notification_type="elicitation_dialog"), BLOCKED_CHIME)

    def test_idle(self) -> None:
        """Ensure chime_for returns the ordinary chime when the session is idle."""
        self.assertEqual(chime_for(notification_type="idle_prompt"), ORDINARY_CHIME)

    def test_unknown(self) -> None:
        """Ensure chime_for returns the ordinary chime when the payload names no type."""
        self.assertEqual(chime_for(notification_type=""), ORDINARY_CHIME)


if __name__ == "__main__":
    unittest.main()
