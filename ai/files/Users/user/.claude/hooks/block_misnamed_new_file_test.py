#!/usr/bin/env python3
"""
Tests for block_misnamed_new_file: which new file names break the naming style.

Covers the name check directly and the stdin/stdout decision contract the hook
exposes to Claude Code.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from typing import Any

from block_misnamed_new_file import find_name_problems
from block_misnamed_new_file import leads_with_test
from block_misnamed_new_file import suggest_name

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "block_misnamed_new_file.py")


def run_hook(payload: dict[str, Any]) -> str:
    """
    Run the hook with a payload on stdin and return what it prints.

    :param payload: Hook payload, any JSON the hook reads from stdin (e.g. {"tool_name": "Write"}).
    :return: Text the hook printed to stdout.
    """
    result = subprocess.run(
        [sys.executable, HOOK_PATH],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout


class LeadsWithTestTest(unittest.TestCase):
    """Test the `leads_with_test` function."""

    def test_returns_true_for_a_test_prefix(self) -> None:
        """Ensure leads_with_test flags a name that puts `test` before its subject."""
        for file_name in ("test_billing.py", "tests_billing.py", "Test-billing.js", "test.billing.sh"):
            with self.subTest(file_name=file_name):
                self.assertTrue(leads_with_test(file_name=file_name))

    def test_returns_false_for_a_test_suffix(self) -> None:
        """Ensure leads_with_test passes a name that puts `test` after its subject."""
        for file_name in ("billing_test.py", "billing.test.js", "billing_test_cases.json", "python-test-style.md"):
            with self.subTest(file_name=file_name):
                self.assertFalse(leads_with_test(file_name=file_name))

    def test_returns_false_for_a_bare_test_name(self) -> None:
        """Ensure leads_with_test passes `test` alone, which has no subject to put first."""
        for file_name in ("test", "test.sh", "tests.py"):
            with self.subTest(file_name=file_name):
                self.assertFalse(leads_with_test(file_name=file_name))

    def test_returns_false_for_a_word_containing_test(self) -> None:
        """Ensure leads_with_test passes a word that only contains `test`, like `latest` or `testing`."""
        for file_name in ("latest_build.sh", "testing_notes.md", "conftest.py"):
            with self.subTest(file_name=file_name):
                self.assertFalse(leads_with_test(file_name=file_name))


class SuggestNameTest(unittest.TestCase):
    """Test the `suggest_name` function."""

    def test_moves_test_behind_the_subject(self) -> None:
        """Ensure suggest_name moves `test` to the end, keeping the separator and extension."""
        cases = {
            "test_billing.py": "billing_test.py",
            "test_read_messages.py": "read_messages_test.py",
            "test-billing.js": "billing-test.js",
            "tests_billing": "billing_tests",
        }
        for file_name, expected in cases.items():
            with self.subTest(file_name=file_name):
                self.assertEqual(suggest_name(file_name=file_name), expected)


class FindNameProblemsTest(unittest.TestCase):
    """Test the `find_name_problems` function."""

    def test_returns_the_test_first_problem(self) -> None:
        """Ensure find_name_problems reports a test-first name with its suggested fix."""
        problems = find_name_problems(file_name="test_billing.py")
        self.assertEqual(len(problems), 1)
        self.assertIn('"billing_test.py"', problems[0])

    def test_returns_nothing_for_a_well_named_file(self) -> None:
        """Ensure find_name_problems returns an empty list when every rule passes."""
        self.assertEqual(find_name_problems(file_name="billing_test.py"), [])


class MainTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def test_denies_a_new_test_first_file(self) -> None:
        """Ensure the hook denies a Write creating a file that leads with `test`."""
        with tempfile.TemporaryDirectory() as directory:
            output = run_hook(
                payload={
                    "tool_name": "Write",
                    "tool_input": {"file_path": os.path.join(directory, "test_billing.py")},
                },
            )

        decision = json.loads(output)["hookSpecificOutput"]
        self.assertEqual(decision["permissionDecision"], "deny")
        self.assertIn('"billing_test.py"', decision["permissionDecisionReason"])

    def test_allows_rewriting_an_existing_test_first_file(self) -> None:
        """Ensure the hook allows a Write to a `test_` file that already exists."""
        with tempfile.TemporaryDirectory() as directory:
            file_path = os.path.join(directory, "test_billing.py")
            with open(file_path, "w") as file:
                file.write("")

            output = run_hook(payload={"tool_name": "Write", "tool_input": {"file_path": file_path}})

        self.assertEqual(output, "")

    def test_allows_a_new_subject_first_file(self) -> None:
        """Ensure the hook allows a Write creating a file that puts `test` last."""
        with tempfile.TemporaryDirectory() as directory:
            output = run_hook(
                payload={
                    "tool_name": "Write",
                    "tool_input": {"file_path": os.path.join(directory, "billing_test.py")},
                },
            )

        self.assertEqual(output, "")

    def test_ignores_other_tools(self) -> None:
        """Ensure the hook prints nothing for a tool other than Write."""
        output = run_hook(payload={"tool_name": "Edit", "tool_input": {"file_path": "/nonexistent/test_billing.py"}})
        self.assertEqual(output, "")


if __name__ == "__main__":
    unittest.main()
