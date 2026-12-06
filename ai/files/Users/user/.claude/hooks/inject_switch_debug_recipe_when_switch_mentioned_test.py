#!/usr/bin/env python3
"""
Tests for inject_switch_debug_recipe_when_switch_mentioned: which prompts report a window or Space switch.
"""

import json
import os
import subprocess
import sys
import unittest

from inject_switch_debug_recipe_when_switch_mentioned_rules import mentions_switch

HOOK_PATH = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "inject_switch_debug_recipe_when_switch_mentioned.py"
)


class MentionsSwitchTest(unittest.TestCase):
    """Test the `mentions_switch` function."""

    def test_matches_a_short_switch_report(self) -> None:
        """Ensure mentions_switch matches a short complaint naming the Space."""
        self.assertTrue(mentions_switch("it switched spaces again"))

    def test_matches_jumped_away(self) -> None:
        """Ensure mentions_switch matches `jumped away`."""
        self.assertTrue(mentions_switch("window jumped away just now"))

    def test_matches_a_terse_report(self) -> None:
        """Ensure mentions_switch matches a terse report that names nothing that moved."""
        self.assertTrue(mentions_switch("fix the switching"))

    def test_skips_a_terse_bare_switch(self) -> None:
        """Ensure mentions_switch skips a terse command using the bare verb."""
        self.assertFalse(mentions_switch("switch branches"))

    def test_skips_a_branch_switch(self) -> None:
        """Ensure mentions_switch skips switching branches, which moves no window."""
        self.assertFalse(mentions_switch("switch to the other branch"))

    def test_skips_a_jump_in_code(self) -> None:
        """Ensure mentions_switch skips jumping to a line."""
        self.assertFalse(mentions_switch("jump to line 40 in the script"))

    def test_skips_a_long_prompt(self) -> None:
        """Ensure mentions_switch skips a paragraph that mentions a window switch in passing."""
        prompt = "build the page and " + "then keep going " * 10 + "without switching windows"
        self.assertFalse(mentions_switch(prompt))


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def run_hook(
        self,
        prompt: str,
    ) -> str:
        """
        Runs the hook for a prompt.

        :param prompt: Prompt text.
        :return: The hook's stdout.
        """
        result = subprocess.run(
            [
                sys.executable,
                HOOK_PATH,
            ],
            input=json.dumps({"prompt": prompt}),
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout

    def test_injects_the_recipe(self) -> None:
        """Ensure the hook injects the recipe for a switch report."""
        output = json.loads(self.run_hook("it jumped to another space"))
        self.assertIn("announce_window_state.log", output["hookSpecificOutput"]["additionalContext"])

    def test_stays_silent_otherwise(self) -> None:
        """Ensure the hook prints nothing for an unrelated prompt."""
        self.assertEqual(self.run_hook("add a test"), "")


if __name__ == "__main__":
    unittest.main()
