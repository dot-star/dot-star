#!/usr/bin/env python3
"""
Tests that `show_space_position.lua` creates nothing for the page dots while page_dots is off.

Each test loads the module in a plain `lua` with
`show_space_position_create_dots_test_stub.lua` standing in for Hammerspoon,
which counts every canvas, timer, watcher and helper the module creates.
"""

import subprocess
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent

# Load the stub first, since the module reads `hs` and its settings as it loads.
LOAD_STEPS = [
    "package.path = arg[1] .. '/?.lua;' .. package.path",
    "require('show_space_position_create_dots_test_stub')",
]


def created_counts(
    page_dots: str,
    steps: list[str],
) -> dict[str, int]:
    """
    Returns how many of each thing the module created.

    :param page_dots: Saved page_dots setting as a Lua literal (e.g. "false").
    :param steps: Lua statements to run once the module has loaded (e.g. "firePendingTimers()").
    :return: Each count by name (e.g. "canvases"), with "reloads" for Hammerspoon reloads.
    """
    script = "\n".join(
        [
            *LOAD_STEPS,
            f"savedSettings['show_space_position.page_dots'] = {page_dots}",
            "require('show_space_position')",
            *steps,
            "reportCounts()",
        ]
    )
    result = subprocess.run(
        ["lua", "-", str(HAMMERSPOON_DIR)],
        capture_output=True,
        check=False,
        input=script,
        text=True,
    )
    if result.returncode != 0:
        raise AssertionError(f"lua failed:\n{result.stderr}")

    counts: dict[str, int] = {}
    for line in result.stdout.splitlines():
        name, count = line.split()
        counts[name] = int(count)
    return counts


class PageDotsCreationTest(unittest.TestCase):
    """Test what `show_space_position.lua` creates with page_dots on and off."""

    def test_off_creates_only_edge_bars(self) -> None:
        """Ensure loading the module creates only the four bars and the swipe hint when page_dots is off."""
        self.assertEqual(
            created_counts(page_dots="false", steps=[]),
            {
                "canvases": 5,
                "eventtaps": 0,
                "helpers": 0,
                "pathwatchers": 0,
                "reloads": 0,
                "repeating_timers": 0,
            },
        )

    def test_on_creates_dots(self) -> None:
        """Ensure loading the module creates the dots' canvases, helper, timers and watchers when page_dots is on."""
        self.assertEqual(
            created_counts(page_dots="true", steps=[]),
            {
                "canvases": 11,
                "eventtaps": 1,
                "helpers": 1,
                "pathwatchers": 1,
                "reloads": 0,
                "repeating_timers": 2,
            },
        )

    def test_off_survives_other_setting_changes(self) -> None:
        """Ensure set redraws without creating dots when another setting changes while page_dots is off."""
        counts = created_counts(
            page_dots="false",
            steps=[
                "showSpacePosition.set('vertical_dots', true)",
                "showSpacePosition.set('page_dots_side', 'left')",
                "showSpacePosition.set('edge_bars', false)",
                "showSpacePosition.holdLiveAnimation(true)",
            ],
        )
        self.assertEqual(counts["canvases"], 5)
        self.assertEqual(counts["repeating_timers"], 0)

    def test_toggle_reloads(self) -> None:
        """Ensure set reloads Hammerspoon once the timer fires when page_dots changes."""
        for page_dots, toggled in (("false", "true"), ("true", "false")):
            with self.subTest(page_dots=page_dots):
                counts = created_counts(
                    page_dots=page_dots,
                    steps=[
                        f"showSpacePosition.set('page_dots', {toggled})",
                        "firePendingTimers()",
                    ],
                )
                self.assertEqual(counts["reloads"], 1)

    def test_unchanged_setting_skips_reload(self) -> None:
        """Ensure set leaves Hammerspoon running when page_dots already holds the value."""
        counts = created_counts(
            page_dots="false",
            steps=[
                "showSpacePosition.set('page_dots', false)",
                "firePendingTimers()",
            ],
        )
        self.assertEqual(counts["reloads"], 0)


if __name__ == "__main__":
    unittest.main()
