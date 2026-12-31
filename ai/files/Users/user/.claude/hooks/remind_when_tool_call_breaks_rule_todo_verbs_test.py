#!/usr/bin/env python3
"""
Tests for remind_when_tool_call_breaks_rule_todo_verbs: which added TODOs lead with something other than a verb.

Covers the first-word judgment, the TODO detection per file type and the
stdin/stdout reminder contract the hook exposes to Claude Code.
"""

import json
import os
import subprocess
import sys
import unittest
from typing import Any

from remind_when_tool_call_breaks_rule_todo_verbs import added_lines
from remind_when_tool_call_breaks_rule_todo_verbs import flagged_todos
from remind_when_tool_call_breaks_rule_todo_verbs import non_verb_reason
from remind_when_tool_call_breaks_rule_todo_verbs import todo_text

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "remind_when_tool_call_breaks_rule.py")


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


class NonVerbReasonTest(unittest.TestCase):
    """Test the `non_verb_reason` function."""

    def test_passes_an_imperative(self) -> None:
        """Ensure non_verb_reason stays quiet on a plain imperative."""
        self.assertIsNone(non_verb_reason("Replace the brew list forks with a cache"))

    def test_passes_an_imperative_ending_in_ss(self) -> None:
        """Ensure non_verb_reason keeps a verb whose base form ends in `ss`."""
        self.assertIsNone(non_verb_reason("Process the queue in batches"))

    def test_passes_an_imperative_ending_in_eed(self) -> None:
        """Ensure non_verb_reason keeps a verb whose base form ends in `eed`."""
        self.assertIsNone(non_verb_reason("Proceed only after the lock clears"))

    def test_passes_a_listed_imperative_with_an_inflected_ending(self) -> None:
        """Ensure non_verb_reason keeps `Embed`, whose base form ends like a past tense."""
        self.assertIsNone(non_verb_reason("Embed the font in the bundle"))

    def test_passes_a_verb_ending_like_a_plural(self) -> None:
        """Ensure non_verb_reason keeps `Alias`, whose base form ends like a plural."""
        self.assertIsNone(non_verb_reason("Alias the old flag"))

    def test_passes_a_verb_ending_like_an_ing_form(self) -> None:
        """Ensure non_verb_reason keeps `Swing`, whose base form ends like an -ing form."""
        self.assertIsNone(non_verb_reason("Swing the default over"))

    def test_reads_past_a_markdown_link(self) -> None:
        """Ensure non_verb_reason judges the word inside a leading link, not the bracket."""
        self.assertIsNone(non_verb_reason("[Fix](https://example.com) the redirect"))

    def test_reads_past_bold(self) -> None:
        """Ensure non_verb_reason judges the word inside leading bold."""
        self.assertIn("`Surface`", non_verb_reason("**Surface** the flag") or "")

    def test_flags_a_leading_identifier(self) -> None:
        """Ensure non_verb_reason flags a TODO that opens on code rather than a verb."""
        self.assertIn("instead of a verb", non_verb_reason("`foo` is slow") or "")

    def test_flags_a_leading_number(self) -> None:
        """Ensure non_verb_reason flags metadata that leads with a figure."""
        self.assertIn("`~`", non_verb_reason("~7.9s baseline. Replace the forks") or "")

    def test_flags_a_noun_first_leader(self) -> None:
        """Ensure non_verb_reason flags `Surface`, a verb that reads as a noun first."""
        self.assertIn("noun", non_verb_reason("Surface wind gusts in the header") or "")

    def test_flags_a_statement_opener(self) -> None:
        """Ensure non_verb_reason flags a TODO that opens a sentence instead of an instruction."""
        self.assertIn("statement", non_verb_reason("This breaks on empty input") or "")

    def test_flags_a_plural_symptom(self) -> None:
        """Ensure non_verb_reason flags a symptom word leading the TODO."""
        self.assertIn("plural", non_verb_reason("errors on every run. Gate on absence.") or "")

    def test_flags_an_ing_form(self) -> None:
        """Ensure non_verb_reason flags a gerund leading the TODO."""
        self.assertIn("-ing", non_verb_reason("Adding retries would help") or "")

    def test_returns_none_for_empty_text(self) -> None:
        """Ensure non_verb_reason stays quiet on a bare `TODO:`."""
        self.assertIsNone(non_verb_reason(""))


class TodoTextTest(unittest.TestCase):
    """Test the `todo_text` function."""

    def test_reads_a_shell_comment(self) -> None:
        """Ensure todo_text pulls the text after a `# TODO:` marker."""
        self.assertEqual(todo_text("    # TODO: Add a cache", in_todo_file=False), "Add a cache")

    def test_reads_a_tagged_comment(self) -> None:
        """Ensure todo_text accepts a `TODO(name):` tag."""
        self.assertEqual(todo_text("// TODO(foo): Fix the race", in_todo_file=False), "Fix the race")

    def test_ignores_a_todo_inside_a_string_literal(self) -> None:
        """Ensure todo_text skips a commented TODO quoted inside a string, as a test fixture writes it."""
        self.assertIsNone(todo_text('    before = "# TODO: Surface the old one"', in_todo_file=False))

    def test_reads_a_comment_after_a_string_holding_an_apostrophe(self) -> None:
        """Ensure todo_text treats a closed string holding an apostrophe as closed."""
        self.assertEqual(todo_text('greet("it\'s") # TODO: Surface the name', in_todo_file=False), "Surface the name")

    def test_ignores_a_quoted_mention(self) -> None:
        """Ensure todo_text skips a docstring naming the `# TODO:` marker itself."""
        self.assertIsNone(todo_text('    """Pull the text after a `# TODO:` marker."""', in_todo_file=False))

    def test_ignores_a_todo_outside_a_comment(self) -> None:
        """Ensure todo_text skips `TODO:` inside a string with no comment marker before it."""
        self.assertIsNone(todo_text('label = "TODO: later"', in_todo_file=False))

    def test_reads_a_checkbox_bullet_in_a_todo_file(self) -> None:
        """Ensure todo_text reads a top-level checkbox bullet in a todo file."""
        self.assertEqual(todo_text("- [ ] Fix the settings button", in_todo_file=True), "Fix the settings button")

    def test_skips_a_nested_bullet_in_a_todo_file(self) -> None:
        """Ensure todo_text leaves a nested option bullet alone."""
        self.assertIsNone(todo_text("  - wind arrows as an option", in_todo_file=True))


class FlaggedTodosTest(unittest.TestCase):
    """Test the `flagged_todos` function."""

    def test_flags_only_added_lines(self) -> None:
        """Ensure flagged_todos ignores a bad TODO the edit didn't add."""
        before = "# TODO: Surface the old one\n"
        after = "# TODO: Surface the old one\n# TODO: Add a new one\n"
        self.assertEqual(flagged_todos(file_path="/tmp/foo.sh", before=before, after=after), [])

    def test_flags_an_added_bad_todo(self) -> None:
        """Ensure flagged_todos reports an added TODO leading with a noun-first word."""
        flagged = flagged_todos(file_path="/tmp/foo.py", before="", after="# TODO: Baseline the lint errors\n")
        self.assertEqual(len(flagged), 1)

    def test_skips_markdown_prose(self) -> None:
        """Ensure flagged_todos leaves a rule doc quoting `# TODO:` alone."""
        after = "- TODOs in code comments (`// TODO:`, `# TODO:`) lead with a verb\n"
        self.assertEqual(flagged_todos(file_path="/tmp/CLAUDE.md", before="", after=after), [])

    def test_checks_a_todo_file(self) -> None:
        """Ensure flagged_todos checks the bullets of a todo.md."""
        flagged = flagged_todos(file_path="/tmp/todo.md", before="", after="- [ ] Surface wind gusts\n")
        self.assertEqual(len(flagged), 1)


class AddedLinesTest(unittest.TestCase):
    """Test the `added_lines` function."""

    def test_returns_inserted_and_replaced_lines(self) -> None:
        """Ensure added_lines returns lines the diff marks as added, in order."""
        self.assertEqual(added_lines("a\nb\nc\n", "a\nB\nc\nd\n"), ["B", "d"])


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def test_reminds_on_an_edit_adding_a_bad_todo(self) -> None:
        """Ensure the hook prints a PostToolUse reminder for an Edit adding a bad TODO."""
        payload = {
            "tool_name": "Edit",
            "tool_input": {
                "file_path": "/tmp/foo.sh",
                "new_string": "# TODO: ~7.9s baseline. Replace the forks\nx=1\n",
                "old_string": "x=1\n",
            },
        }
        output = json.loads(run_hook(payload))
        self.assertEqual(output["hookSpecificOutput"]["hookEventName"], "PostToolUse")
        self.assertIn("~7.9s baseline", output["hookSpecificOutput"]["additionalContext"])

    def test_stays_silent_on_a_good_write(self) -> None:
        """Ensure the hook prints nothing for a Write whose TODO leads with a verb."""
        payload = {
            "tool_name": "Write",
            "tool_input": {
                "content": "# TODO: Replace the forks with a cache\n",
                "file_path": "/tmp/foo.sh",
            },
        }
        self.assertEqual(run_hook(payload), "")

    def test_stays_silent_on_other_tools(self) -> None:
        """Ensure the hook prints nothing for a Bash call."""
        self.assertEqual(run_hook({"tool_input": {"command": "# TODO: Surface it"}, "tool_name": "Bash"}), "")


if __name__ == "__main__":
    unittest.main()
