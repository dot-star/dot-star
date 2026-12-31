#!/usr/bin/env python3
"""
Tests for inject_hint_when_prompt_matches_run_link: which prompts read as a bare run link.
"""

import json
import os
import subprocess
import sys
import unittest

from inject_hint_when_prompt_matches_run_link import run_link_hint

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "inject_hint_when_prompt_matches.py")

RUN_URL = "https://github.com/foo/bar/actions/runs/1234567"

BARE_LINKS = [
    ("bare run link", RUN_URL),
    ("bare job link copied with its PR query", f"{RUN_URL}/job/7654321?pr=12"),
    ("bare run link with surrounding whitespace", f"  {RUN_URL}\n"),
    ("bare run link to a retry attempt", f"{RUN_URL}/attempts/2"),
    ("bare job link to a log line", f"{RUN_URL}/job/7654321#step:4:12"),
]

OTHER_PROMPTS = [
    ("run link after typed words", f"why did this fail? {RUN_URL}"),
    ("run link before typed words", f"{RUN_URL} only the lint job matters"),
    ("run link with typed words on the next line", f"{RUN_URL}\nwhy did this fail?"),
    ("run id running into other characters", f"{RUN_URL}x"),
    ("link to the Actions tab with no run", "https://github.com/foo/bar/actions"),
    ("plain prompt", "fix the upload retry"),
]


class RunLinkHintTest(unittest.TestCase):
    """Test the `run_link_hint` function."""

    def test_names_run_for_bare_link(self) -> None:
        """Ensure run_link_hint names the run for a prompt holding nothing but its link."""
        for label, prompt in BARE_LINKS:
            with self.subTest(label):
                self.assertIn("run 1234567 in foo/bar", run_link_hint(prompt) or "")

    def test_skips_other_prompts(self) -> None:
        """Ensure run_link_hint stays silent on a link among typed words and on no run link."""
        for label, prompt in OTHER_PROMPTS:
            with self.subTest(label):
                self.assertIsNone(run_link_hint(prompt))


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def test_injects_the_hint(self) -> None:
        """Ensure the hook prints the hint as UserPromptSubmit context."""
        result = subprocess.run(
            [
                sys.executable,
                HOOK_PATH,
            ],
            input=json.dumps({"prompt": RUN_URL}),
            capture_output=True,
            text=True,
            check=True,
        )
        output = json.loads(result.stdout)["hookSpecificOutput"]
        self.assertEqual(output["hookEventName"], "UserPromptSubmit")
        self.assertIn("gh run view 1234567 --repo foo/bar --log-failed", output["additionalContext"])


if __name__ == "__main__":
    unittest.main()
