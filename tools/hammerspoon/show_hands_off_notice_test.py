#!/usr/bin/env python3
"""
Tests that the hands-off countdown waits for the user to let go, then clears the screen.

Each test loads `show_hands_off_notice.lua` in a plain `lua` with
`show_hands_off_notice_test_stub.lua` standing in for Hammerspoon.
"""

import subprocess
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent

LOAD_STEPS = [
    "package.path = arg[1] .. '/?.lua'",
    "require('show_hands_off_notice_test_stub')",
    "local notice = require('show_hands_off_notice')",
]


def notice_after(steps: list[str]) -> str:
    """
    Returns the notice's state and title after running some steps.

    :param steps: Lua statements to run once the notice has loaded (e.g. "passSeconds(1)").
    :return: State and title (e.g. "counting: ✋ Hands off in 3").
    """
    result = subprocess.run(
        ["lua", "-", str(HAMMERSPOON_DIR)],
        capture_output=True,
        check=False,
        input="\n".join([*LOAD_STEPS, *steps, "reportNotice(notice)"]),
        text=True,
    )
    if result.returncode != 0:
        raise AssertionError(f"lua failed:\n{result.stderr}")
    return result.stdout.strip()


class HandsOffNoticeTest(unittest.TestCase):
    """Test the hands-off notice."""

    def test_countdown_ticks(self) -> None:
        """Ensure start counts down when the keyboard and mouse stay still."""
        self.assertEqual(
            notice_after(["notice.start('Watching a tab')", "passSeconds(1.5)"]),
            "counting: ✋ Hands off in 2",
        )

    def test_countdown_clears_the_screen(self) -> None:
        """Ensure start removes the notice and reports clear when the count ends."""
        self.assertEqual(
            notice_after(["notice.start('Watching a tab')", "passSeconds(4)"]),
            "clear: nothing shown",
        )

    def test_keypress_restarts_the_count(self) -> None:
        """Ensure start counts from the top again when a key is pressed."""
        self.assertEqual(
            notice_after(
                [
                    "notice.start('Watching a tab')",
                    "passSeconds(2.5)",
                    "pressKey()",
                    "passSeconds(0.5)",
                ]
            ),
            "counting: ✋ Hands off in 3",
        )

    def test_gives_up_on_steady_typing(self) -> None:
        """Ensure start removes the notice and reports still in use when the typing never stops."""
        self.assertEqual(
            notice_after(
                [
                    "notice.start('Watching a tab')",
                    "for _ = 1, 35 do pressKey() passSeconds(1) end",
                ]
            ),
            "still in use: nothing shown",
        )

    def test_finish_shows_the_all_clear(self) -> None:
        """Ensure finish shows the all-clear when a test ends."""
        self.assertEqual(
            notice_after(
                [
                    "notice.start('Watching a tab')",
                    "passSeconds(4)",
                    "notice.finish()",
                ]
            ),
            "idle: 🤘 Good to go again",
        )

    def test_finish_removes_the_all_clear(self) -> None:
        """Ensure finish takes the all-clear down when its time is up."""
        self.assertEqual(
            notice_after(["notice.finish()", "passSeconds(3)"]),
            "idle: nothing shown",
        )


if __name__ == "__main__":
    unittest.main()
