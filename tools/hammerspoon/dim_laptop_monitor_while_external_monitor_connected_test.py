#!/usr/bin/env python3
"""
Tests that the laptop screen goes dark only while the right external monitor is connected.

Each test loads `dim_laptop_monitor_while_external_monitor_connected.lua` in a
plain `lua` with `dim_laptop_monitor_while_external_monitor_connected_test_stub.lua`
standing in for Hammerspoon, plus a temporary folder standing in for
`~/.hammerspoon/`, where the optional config file lives.
"""

import subprocess
import tempfile
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent
CONFIG_FILE_NAME = "dim_laptop_monitor_while_external_monitor_connected_config.lua"
NAMED_MONITOR_CONFIG = "return { external_monitor_name = 'Named Monitor' }"

# Load the stub before the dimmer, which reads `hs` as it loads, and mute the dimmer's own messages.
LOAD_STEPS = [
    "package.path = arg[1] .. '/?.lua;' .. arg[2] .. '/?.lua'",
    "reportLine = print",
    "print = function() end",
    "require('dim_laptop_monitor_while_external_monitor_connected_test_stub')",
    "require('dim_laptop_monitor_while_external_monitor_connected')",
]


def run_dimmer(
    config: str | None,
    steps: list[str],
) -> subprocess.CompletedProcess[str]:
    """
    Runs some steps against a freshly loaded dimmer.

    :param config: Contents of the machine's config file, or None for a machine without one.
    :param steps: Lua statements to run once the dimmer has loaded (e.g. "endDelay()").
    :return: The finished `lua` process.
    """
    with tempfile.TemporaryDirectory() as config_dir:
        if config is not None:
            Path(config_dir, CONFIG_FILE_NAME).write_text(config)
        return subprocess.run(
            ["lua", "-", str(HAMMERSPOON_DIR), config_dir],
            capture_output=True,
            check=False,
            input="\n".join([*LOAD_STEPS, *steps]),
            text=True,
        )


def brightness_after(
    config: str | None,
    steps: list[str],
) -> float:
    """
    Returns the laptop screen's brightness after running some steps.

    :param config: Contents of the machine's config file, or None for a machine without one.
    :param steps: Lua statements to run once the dimmer has loaded (e.g. "endDelay()").
    :return: Brightness from 0 (dark) to 1 (full).
    """
    result = run_dimmer(config=config, steps=[*steps, "reportBrightness()"])
    if result.returncode != 0:
        raise AssertionError(f"lua failed:\n{result.stderr}")
    return float(result.stdout)


class MonitorChoiceTest(unittest.TestCase):
    """Test which external monitors turn the laptop screen off."""

    def test_any_monitor_dims_without_config(self) -> None:
        """Ensure update turns the laptop screen off for any external monitor when no config exists."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=["attachMonitors({ 'Some Monitor' })", "endDelay()"],
            ),
            0,
        )

    def test_any_monitor_dims_when_config_names_none(self) -> None:
        """Ensure update turns the laptop screen off for any external monitor when the config sets no name."""
        self.assertEqual(
            brightness_after(
                config="return {}",
                steps=["attachMonitors({ 'Some Monitor' })", "endDelay()"],
            ),
            0,
        )

    def test_named_monitor_dims(self) -> None:
        """Ensure update turns the laptop screen off when the configured monitor is attached."""
        self.assertEqual(
            brightness_after(
                config=NAMED_MONITOR_CONFIG,
                steps=["attachMonitors({ 'Named Monitor' })", "endDelay()"],
            ),
            0,
        )

    def test_other_monitor_leaves_laptop_lit(self) -> None:
        """Ensure update leaves the laptop screen on when only an unconfigured monitor is attached."""
        self.assertEqual(
            brightness_after(
                config=NAMED_MONITOR_CONFIG,
                steps=["attachMonitors({ 'Some Monitor' })", "endDelay()"],
            ),
            1,
        )

    def test_laptop_alone_stays_lit(self) -> None:
        """Ensure update leaves the laptop screen on when it is the only screen."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=["attachMonitors({})", "endDelay()"],
            ),
            1,
        )

    def test_broken_config_reports_error(self) -> None:
        """Ensure update fails naming the config file when the config has a syntax error."""
        result = run_dimmer(config="return {", steps=["attachMonitors({ 'Some Monitor' })"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(CONFIG_FILE_NAME, result.stderr)


class RestoreTest(unittest.TestCase):
    """Test how the laptop screen comes back once the monitor is gone."""

    def test_unplug_restores_brightness(self) -> None:
        """Ensure update restores the earlier brightness when the monitor is unplugged."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=[
                    "setLaptopBrightness(0.95)",
                    "attachMonitors({ 'Some Monitor' })",
                    "endDelay()",
                    "attachMonitors({})",
                ],
            ),
            0.95,
        )

    def test_low_brightness_restores_to_minimum(self) -> None:
        """Ensure update restores to the minimum brightness when the earlier one was lower."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=[
                    "setLaptopBrightness(0.2)",
                    "attachMonitors({ 'Some Monitor' })",
                    "endDelay()",
                    "attachMonitors({})",
                ],
            ),
            0.875,
        )

    def test_unplug_inside_delay_cancels_dim(self) -> None:
        """Ensure update cancels the pending dim when the monitor is unplugged before the delay ends."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=[
                    "attachMonitors({ 'Some Monitor' })",
                    "attachMonitors({})",
                    "endDelay()",
                ],
            ),
            1,
        )

    def test_unplug_with_lid_closed_restores_on_open(self) -> None:
        """Ensure update restores the brightness when the lid opens after an unplug with the lid closed."""
        self.assertEqual(
            brightness_after(
                config=None,
                steps=[
                    "attachMonitors({ 'Some Monitor' })",
                    "endDelay()",
                    "closeLid({ 'Some Monitor' })",
                    "closeLid({})",
                    "attachMonitors({})",
                ],
            ),
            1,
        )


if __name__ == "__main__":
    unittest.main()
