#!/usr/bin/env python3
"""
Tests that keep the alternate clock in the top-right corner of the screen its Space is on.

Each test loads `display_alternate_clock.lua` in a plain `lua` with
`display_alternate_clock_test_stub.lua` standing in for Hammerspoon: an
external screen holding Space 1, with a laptop to its right, set lower, holding
desktop Space 2 and full-screen Space 3.
"""

import subprocess
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent

# Load the stub before the clock, which reads `hs` as it loads, and mute the clock's own load message.
LOAD_STEPS = [
    "package.path = arg[1] .. '/?.lua;' .. package.path",
    "require('display_alternate_clock_test_stub')",
    "local realPrint = print",
    "print = function() end",
    "require('display_alternate_clock')",
    "print = realPrint",
]

# Locate a clock as its left edge, its first row's top and its second row's top.
ClockPlace = tuple[int, int, int]

EXTERNAL_DESKTOP_CORNER: ClockPlace = (2780, 24, 43)
EXTERNAL_FULL_SCREEN_CORNER: ClockPlace = (2780, 40, 59)
LAPTOP_DESKTOP_CORNER: ClockPlace = (4280, 224, 243)
LAPTOP_FULL_SCREEN_CORNER: ClockPlace = (4280, 240, 259)


def clock_places(steps: list[str]) -> dict[int, ClockPlace]:
    """
    Returns where every Space's clock sits after running some steps.

    :param steps: Lua statements to run once the clock has loaded (e.g. "focusSpace(2)").
    :return: Each visited Space's clock place, by Space.
    """
    script = "\n".join([*LOAD_STEPS, *steps, "reportClocks()"])
    result = subprocess.run(
        ["lua", "-", str(HAMMERSPOON_DIR)],
        capture_output=True,
        check=False,
        input=script,
        text=True,
    )
    if result.returncode != 0:
        raise AssertionError(f"lua failed:\n{result.stderr}")

    places: dict[int, ClockPlace] = {}
    for line in result.stdout.splitlines():
        space, left, first_top, second_top = line.split()
        places[int(space)] = (int(left), int(first_top), int(second_top))
    return places


class AlternateClockPlacementTest(unittest.TestCase):
    """Test where `display_alternate_clock.lua` places each Space's clock."""

    def test_each_clock_sits_on_its_own_screen(self) -> None:
        """Ensure showClockOnFocusedSpace uses the corner of the Space's own screen when screens differ."""
        self.assertEqual(
            clock_places(
                steps=[
                    "focusSpace(2)",
                    "focusSpace(3)",
                ]
            ),
            {
                1: EXTERNAL_DESKTOP_CORNER,
                2: LAPTOP_DESKTOP_CORNER,
                3: LAPTOP_FULL_SCREEN_CORNER,
            },
        )

    def test_repositioning_ignores_focused_screen(self) -> None:
        """Ensure update_clock_position leaves the other screen's clock in place when the laptop has focus."""
        self.assertEqual(
            clock_places(
                steps=[
                    "focusSpace(2)",
                    "update_clock_position()",
                ]
            ),
            {
                1: EXTERNAL_DESKTOP_CORNER,
                2: LAPTOP_DESKTOP_CORNER,
            },
        )

    def test_resolution_change_moves_clock(self) -> None:
        """Ensure the screen watcher moves the clock when only a screen's resolution changes."""
        self.assertEqual(
            clock_places(
                steps=[
                    # Report the screens once first, so the change under test keeps their number the same.
                    "changeScreen('external', { x = 0, y = 0, w = 3000, h = 1400 })",
                    "changeScreen('external', { x = 0, y = 0, w = 2000, h = 1000 })",
                ]
            ),
            {
                1: (1780, 24, 43),
            },
        )

    def test_closed_lid_moves_clocks_to_remaining_screen(self) -> None:
        """Ensure the screen watcher moves the laptop's clocks when its Spaces land on the external screen."""
        self.assertEqual(
            clock_places(
                steps=[
                    "focusSpace(2)",
                    "focusSpace(3)",
                    "screenBySpace = { 'external', 'external', 'external' }",
                    "changeScreen('laptop', nil)",
                ]
            ),
            {
                1: EXTERNAL_DESKTOP_CORNER,
                2: EXTERNAL_DESKTOP_CORNER,
                3: EXTERNAL_FULL_SCREEN_CORNER,
            },
        )

    def test_visit_follows_space_that_changed_screens(self) -> None:
        """Ensure showClockOnFocusedSpace moves an existing clock when its Space changed screens with no screen change."""
        self.assertEqual(
            clock_places(
                steps=[
                    "screenBySpace[2] = 'external'",
                    "focusSpace(2)",
                    "screenBySpace[2] = 'laptop'",
                    "focusSpace(2)",
                ]
            ),
            {
                1: EXTERNAL_DESKTOP_CORNER,
                2: LAPTOP_DESKTOP_CORNER,
            },
        )

    def test_inset_keeps_clock_in_title_bar(self) -> None:
        """Ensure clockLeft and clockTop place the clock in the title bar, left of the dots, when they ask for an inset."""
        self.assertEqual(
            clock_places(
                steps=[
                    "showSpacePosition = { clockRightInset = function() return 100 end }",
                    "focusSpace(3)",
                ]
            )[3],
            (4180, 201, 220),
        )


if __name__ == "__main__":
    unittest.main()
