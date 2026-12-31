#!/usr/bin/env python3
"""
Tests that keep every window layout inside the part of the screen the Dock and menu bar leave free.

Each test loads `add_window_movement_hotkeys.lua` in a plain `lua` with
`add_window_movement_hotkeys_test_stub.lua` standing in for Hammerspoon: a
second display with the Dock on its left and a 1200 by 900 usable area.
"""

import subprocess
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent

# Load the stub before the layouts, which read `hs` as they load.
LOAD_STEPS = [
    "package.path = arg[1] .. '/?.lua;' .. package.path",
    "require('add_window_movement_hotkeys_test_stub')",
    "require('add_window_movement_hotkeys')",
]

# Locate a window as its left edge, top edge, width and height inside the usable area.
WindowPlace = tuple[int, int, int, int]

FIRST_PRESS_PLACES: dict[str, WindowPlace] = {
    "bottom": (0, 450, 1200, 450),
    "bottom-left": (0, 450, 600, 450),
    "bottom-right": (600, 450, 600, 450),
    "first-third": (0, 0, 400, 900),
    "first-two-thirds": (0, 0, 800, 900),
    "fullscreen": (0, 0, 1200, 900),
    "last-two-thirds": (400, 0, 800, 900),
    "left": (0, 0, 600, 900),
    "left-third": (200, 0, 400, 900),
    "middle-half": (300, 0, 600, 900),
    "middle-two-thirds": (200, 0, 800, 900),
    "right": (600, 0, 600, 900),
    "right-third": (600, 0, 400, 900),
    "second-third": (400, 0, 400, 900),
    "third-third": (800, 0, 400, 900),
    "top": (0, 0, 1200, 450),
    "top-left": (0, 0, 600, 450),
    "top-right": (600, 0, 600, 450),
}


def places_after_presses(
    direction: str,
    presses: int,
) -> list[WindowPlace]:
    """
    Returns where the window sits after each press of one layout's hotkey.

    :param direction: Layout name `move_to` takes (e.g. "first-third").
    :param presses: Number of times to press the hotkey.
    :return: The window's place after each press, in order.
    """
    steps = [f"move_to('{direction}')()", "reportWindow()"] * presses
    result = subprocess.run(
        ["lua", "-", str(HAMMERSPOON_DIR)],
        capture_output=True,
        check=False,
        input="\n".join([*LOAD_STEPS, *steps]),
        text=True,
    )
    if result.returncode != 0:
        raise AssertionError(f"lua failed:\n{result.stderr}")

    places: list[WindowPlace] = []
    for line in result.stdout.splitlines():
        left, top, width, height = line.split()
        places.append((int(left), int(top), int(width), int(height)))
    return places


class WindowLayoutTest(unittest.TestCase):
    """Test where `move_to` places the focused window."""

    def test_first_press_stays_inside_usable_area(self) -> None:
        """Ensure move_to measures every layout from the usable area's corner when a side Dock insets it."""
        for direction, place in FIRST_PRESS_PLACES.items():
            with self.subTest(direction=direction):
                self.assertEqual(
                    places_after_presses(direction=direction, presses=1),
                    [place],
                )

    def test_repeated_presses_cycle_right_side_widths(self) -> None:
        """Ensure move_to steps through the right side's widths, flush with its edge, then wraps around."""
        self.assertEqual(
            places_after_presses(direction="right", presses=4),
            [
                (600, 0, 600, 900),
                (800, 0, 400, 900),
                (400, 0, 800, 900),
                (600, 0, 600, 900),
            ],
        )


if __name__ == "__main__":
    unittest.main()
