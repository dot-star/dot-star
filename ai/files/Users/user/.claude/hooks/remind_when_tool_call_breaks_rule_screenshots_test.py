#!/usr/bin/env python3
"""
Tests for remind_when_tool_call_breaks_rule_screenshots: which screenshot scripts capture at less than full quality.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from typing import Any

from remind_when_tool_call_breaks_rule_screenshots import screenshot_issues
from remind_when_tool_call_breaks_rule_screenshots import touches_capture

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "remind_when_tool_call_breaks_rule.py")

GOOD_PUPPETEER = """const puppeteer = require("puppeteer");
const browser = await puppeteer.launch();
await page.setViewport({ width: 800, height: 480, deviceScaleFactor: 2 });
await page.screenshot({ path: "01-1_after.png" });
"""


def run_hook(payload: dict[str, Any]) -> str:
    """
    Runs the hook with a payload on stdin.

    :param payload: Hook payload.
    :return: The hook's stdout.
    """
    result = subprocess.run(
        [
            sys.executable,
            HOOK_PATH,
        ],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout


class ScreenshotIssuesTest(unittest.TestCase):
    """Test the `screenshot_issues` function."""

    def test_passes_a_retina_png_capture(self) -> None:
        """Ensure screenshot_issues stays quiet on a 2x PNG capture."""
        self.assertEqual(screenshot_issues(GOOD_PUPPETEER), [])

    def test_flags_a_missing_scale_factor(self) -> None:
        """Ensure screenshot_issues flags a viewport with no scale factor."""
        script = GOOD_PUPPETEER.replace(", deviceScaleFactor: 2", "")
        self.assertEqual(screenshot_issues(script), ["no device scale factor, so the capture renders at 1x"])

    def test_flags_a_scale_factor_of_one(self) -> None:
        """Ensure screenshot_issues flags a scale factor spelled out as 1."""
        script = GOOD_PUPPETEER.replace("deviceScaleFactor: 2", "deviceScaleFactor: 1")
        self.assertEqual(screenshot_issues(script), ["device scale factor set to 1"])

    def test_keeps_a_fractional_scale_factor(self) -> None:
        """Ensure screenshot_issues reads `1.5` as a deliberate factor, not the default."""
        script = GOOD_PUPPETEER.replace("deviceScaleFactor: 2", "deviceScaleFactor: 1.5")
        self.assertEqual(screenshot_issues(script), [])

    def test_flags_jpeg_output(self) -> None:
        """Ensure screenshot_issues flags a JPEG capture."""
        script = GOOD_PUPPETEER.replace('"01-1_after.png"', '"01-1_after.jpg", type: "jpeg"')
        self.assertIn("JPEG output or a quality setting; save lossless PNG", screenshot_issues(script))

    def test_flags_a_downscale(self) -> None:
        """Ensure screenshot_issues flags a sips resample after the capture."""
        command = "chrome --headless --screenshot=out.png https://example.com && sips --resampleWidth 400 out.png"
        self.assertIn("downscales the capture afterward", screenshot_issues(command))

    def test_skips_text_without_a_browser_driver(self) -> None:
        """Ensure screenshot_issues skips text that only mentions screenshots."""
        self.assertEqual(screenshot_issues("Take a screenshot( of the page by hand"), [])

    def test_skips_code_that_names_puppeteer_without_launching_it(self) -> None:
        """Ensure screenshot_issues skips code that names Puppeteer and a capture but never launches a browser."""
        self.assertEqual(screenshot_issues('MARKERS = ("puppeteer", "screenshot(", "quality:")'), [])


class TouchesCaptureTest(unittest.TestCase):
    """Test the `touches_capture` function."""

    def test_finds_a_lone_capture_call(self) -> None:
        """Ensure touches_capture reads an edit that changes only the capture call."""
        self.assertTrue(touches_capture('await page.screenshot({ path: "a.jpg", type: "jpeg" });'))

    def test_finds_a_lone_downscale(self) -> None:
        """Ensure touches_capture reads an edit that adds only a downscale."""
        self.assertTrue(touches_capture("sips --resampleWidth 800 a.png"))

    def test_skips_unrelated_code(self) -> None:
        """Ensure touches_capture stays quiet for an edit away from the capture."""
        self.assertFalse(touches_capture("const width = 800;"))


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def test_reminds_on_a_write(self) -> None:
        """Ensure the hook prints a reminder for a Write of a 1x capture script."""
        payload = {
            "tool_input": {
                "content": GOOD_PUPPETEER.replace(", deviceScaleFactor: 2", ""),
                "file_path": "/tmp/shoot.js",
            },
            "tool_name": "Write",
        }
        output = json.loads(run_hook(payload))
        self.assertIn("deviceScaleFactor: 2", output["hookSpecificOutput"]["additionalContext"])

    def edit_payload(
        self,
        content: str,
        new_string: str,
    ) -> dict[str, Any]:
        """
        Writes a script as an Edit already left it and builds the PostToolUse payload.

        :param content: Script text after the edit.
        :param new_string: The edit's replacement text.
        :return: The payload.
        """
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        file_path = os.path.join(scratch.name, "shoot.js")
        with open(file_path, "w", encoding="utf-8") as handle:
            handle.write(content)

        return {
            "tool_input": {"file_path": file_path, "new_string": new_string, "old_string": "x"},
            "tool_name": "Edit",
        }

    def test_reminds_on_an_edit_to_only_the_capture_call(self) -> None:
        """Ensure an Edit that switches the capture to JPEG checks the whole file."""
        capture = 'await page.screenshot({ path: "a.jpg", type: "jpeg" });'
        content = GOOD_PUPPETEER.replace('await page.screenshot({ path: "01-1_after.png" });', capture)
        output = json.loads(run_hook(self.edit_payload(content, new_string=capture)))
        self.assertIn("JPEG", output["hookSpecificOutput"]["additionalContext"])

    def test_stays_silent_on_an_edit_away_from_the_capture(self) -> None:
        """Ensure an Edit elsewhere in a flawed script stays quiet."""
        content = GOOD_PUPPETEER.replace(", deviceScaleFactor: 2", "")
        self.assertEqual(run_hook(self.edit_payload(content, new_string="const width = 800;")), "")

    def test_stays_silent_on_a_clean_command(self) -> None:
        """Ensure the hook prints nothing for a Bash command with no capture."""
        self.assertEqual(run_hook({"tool_input": {"command": "ls"}, "tool_name": "Bash"}), "")


if __name__ == "__main__":
    unittest.main()
