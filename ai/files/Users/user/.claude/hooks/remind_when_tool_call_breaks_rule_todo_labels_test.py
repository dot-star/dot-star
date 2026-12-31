#!/usr/bin/env python3
"""
Tests for remind_when_tool_call_breaks_rule_todo_labels: which edits leave a todo without its labels.

    Usage:
        python ai/files/Users/user/.claude/hooks/remind_when_tool_call_breaks_rule_todo_labels_test.py
"""

import json
import os
import subprocess
import tempfile
import unittest
from typing import Any

HOOKS_DIR = os.path.dirname(os.path.abspath(__file__))
HOOK_PATH = os.path.join(HOOKS_DIR, "remind_when_tool_call_breaks_rule.py")

LABELED = "- [ ] Fix the foo\n  P2\n  S3\n"
UNLABELED = "- [ ] Fix the bar\n"


def run_hook(
    name: str,
    after: str,
    tool_name: str,
    tool_input: dict[str, Any],
    tool_response: dict[str, Any],
) -> str:
    """
    Runs the hook against a file already holding the edit's result.

    :param name: File name to write.
    :param after: The file's contents after the edit.
    :param tool_name: Tool the payload names (e.g. "Edit").
    :param tool_input: The tool's arguments, minus `file_path`.
    :param tool_response: The tool's result.
    :return: The reminder text, or an empty string when the hook stayed silent.
    """
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(after)
        payload = {
            "tool_name": tool_name,
            "tool_input": {**tool_input, "file_path": path},
            "tool_response": tool_response,
        }
        result = subprocess.run(
            [HOOK_PATH],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        )
    if result.stdout == "":
        return ""
    return json.loads(result.stdout)["hookSpecificOutput"]["additionalContext"]


def run_edit(
    name: str,
    before: str,
    old_string: str,
    new_string: str,
) -> str:
    """
    Runs the hook for an Edit of one place in the file.

    :param name: File name to write.
    :param before: The file's contents before the edit.
    :param old_string: Text the edit replaces.
    :param new_string: Text the edit puts there.
    :return: The reminder text, or an empty string when the hook stayed silent.
    """
    return run_hook(
        name=name,
        after=before.replace(old_string, new_string, 1),
        tool_name="Edit",
        tool_input={"old_string": old_string, "new_string": new_string},
        tool_response={},
    )


class EditTest(unittest.TestCase):
    """Test the hook on `Edit` calls."""

    def test_flags_added_entry(self) -> None:
        """Ensure the hook names an entry added without labels."""
        reminder = run_edit(name="todo.md", before=LABELED, old_string="  S3\n", new_string=f"  S3\n{UNLABELED}")
        self.assertIn("- line 4: Fix the bar", reminder)

    def test_flags_stripped_label(self) -> None:
        """Ensure the hook names an entry whose label the edit removed."""
        reminder = run_edit(name="todo.md", before=LABELED, old_string="foo\n  P2\n", new_string="foo\n")
        self.assertIn("- line 1: Fix the foo", reminder)

    def test_passes_reworded_head_of_labeled_entry(self) -> None:
        """Ensure the hook stays silent when the labels sit outside the edited lines."""
        self.assertEqual(run_edit(name="todo.md", before=LABELED, old_string="foo", new_string="baz"), "")

    def test_passes_entry_already_unlabeled(self) -> None:
        """Ensure the hook stays silent on an unlabeled entry the edit didn't touch."""
        before = UNLABELED + LABELED
        self.assertEqual(run_edit(name="todo.md", before=before, old_string="  P2", new_string="  P1"), "")

    def test_passes_other_markdown(self) -> None:
        """Ensure the hook stays silent on a checklist outside a todo.md."""
        reminder = run_edit(name="README.md", before=LABELED, old_string="  S3\n", new_string=f"  S3\n{UNLABELED}")
        self.assertEqual(reminder, "")


class WriteTest(unittest.TestCase):
    """Test the hook on `Write` calls."""

    def test_flags_entry_in_new_file(self) -> None:
        """Ensure the hook names an unlabeled entry in a new file."""
        reminder = run_hook(
            name="todo.md",
            after=UNLABELED,
            tool_name="Write",
            tool_input={"content": UNLABELED},
            tool_response={"originalFile": None},
        )
        self.assertIn("- line 1: Fix the bar", reminder)

    def test_passes_entry_carried_over(self) -> None:
        """Ensure the hook stays silent on an entry the overwritten file already held unlabeled."""
        after = UNLABELED + LABELED
        reminder = run_hook(
            name="todo.md",
            after=after,
            tool_name="Write",
            tool_input={"content": after},
            tool_response={"originalFile": UNLABELED},
        )
        self.assertEqual(reminder, "")


if __name__ == "__main__":
    unittest.main()
