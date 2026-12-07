#!/usr/bin/env python3
"""
Tests for deny_prune_mark_while_background_tasks_run: which background commands still run when the prune mark lands.

Covers the transcript reading on hand-built entries and the hook end to end
against a transcript file.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from typing import Any

from deny_prune_mark_while_background_tasks_run_rules import is_prune_mark
from deny_prune_mark_while_background_tasks_run_rules import running_commands
from deny_prune_mark_while_background_tasks_run_rules import writes_prune_mark

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "deny_prune_mark_while_background_tasks_run.py")

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"


def started(
    tool_use_id: str,
    command_id: str,
    command: str,
    flagged: bool,
    result: str | None,
) -> list[dict[str, Any]]:
    """
    Builds the entries for a Bash command moved to the background.

    :param tool_use_id: Id of the tool call.
    :param command_id: Background id Claude Code announces.
    :param command: The command text.
    :param flagged: Whether the call asked for the background with `run_in_background`.
    :param result: Tool result text, when not Claude Code's own announcement.
    :return: The assistant call and its tool result.
    """
    tool_input: dict[str, Any] = {"command": command}
    if flagged:
        tool_input["run_in_background"] = True

    if result is None:
        result = f"Command running in background with ID: {command_id}. Output is being written to: /tmp/x"

    return [
        {
            "message": {
                "content": [
                    {
                        "id": tool_use_id,
                        "input": tool_input,
                        "name": "Bash",
                        "type": "tool_use",
                    }
                ]
            },
            "type": "assistant",
        },
        {
            "message": {
                "content": [
                    {
                        "content": result,
                        "tool_use_id": tool_use_id,
                        "type": "tool_result",
                    }
                ]
            },
            "type": "user",
        },
    ]


def notified(
    command_id: str,
    status: str,
) -> dict[str, Any]:
    """
    Builds a task notification entry as Claude Code queues it.

    :param command_id: Background id the notification reports.
    :param status: Final status.
    :return: The entry.
    """
    prompt = f"<task-notification>\n<task-id>{command_id}</task-id>\n<status>{status}</status>\n</task-notification>"
    return {"attachment": {"prompt": prompt, "type": "queued_command"}, "type": "attachment"}


class RunningCommandsTest(unittest.TestCase):
    """Test the `running_commands` function."""

    def test_lists_a_command_never_stopped(self) -> None:
        """Ensure running_commands lists a background command with no notification or stop."""
        entries = started(
            tool_use_id="toolu_1", command_id="bfoo1", command="php -S localhost:8000", flagged=True, result=None
        )
        self.assertEqual(running_commands(entries), {"bfoo1": "php -S localhost:8000"})

    def test_drops_a_command_that_finished(self) -> None:
        """Ensure running_commands drops a command a notification reported completed."""
        entries = [
            *started(tool_use_id="toolu_1", command_id="bfoo1", command="sleep 2", flagged=True, result=None),
            notified("bfoo1", "completed"),
        ]
        self.assertEqual(running_commands(entries), {})

    def test_drops_a_command_stopped_by_task_stop(self) -> None:
        """Ensure running_commands drops a command TaskStop named."""
        stop = {
            "message": {
                "content": [{"id": "toolu_2", "input": {"task_id": "bfoo1"}, "name": "TaskStop", "type": "tool_use"}]
            },
            "type": "assistant",
        }
        entries = [
            *started(tool_use_id="toolu_1", command_id="bfoo1", command="npm run dev", flagged=True, result=None),
            stop,
        ]
        self.assertEqual(running_commands(entries), {})

    def test_ignores_an_id_the_assistant_only_quoted(self) -> None:
        """Ensure running_commands keeps a command whose id only appears in the assistant's own grep."""
        quote = {
            "message": {
                "content": [
                    {
                        "id": "toolu_3",
                        "input": {"command": "grep '<task-id>bfoo1</task-id> <status>completed</status>' log"},
                        "name": "Bash",
                        "type": "tool_use",
                    }
                ]
            },
            "type": "assistant",
        }
        entries = [
            *started(tool_use_id="toolu_1", command_id="bfoo1", command="npm run dev", flagged=True, result=None),
            quote,
        ]
        self.assertEqual(list(running_commands(entries)), ["bfoo1"])

    def test_lists_a_command_backgrounded_without_the_flag(self) -> None:
        """Ensure running_commands trusts the background announcement over the call's input flag."""
        entries = started(tool_use_id="toolu_1", command_id="bfoo1", command="npm test", flagged=False, result=None)
        self.assertEqual(list(running_commands(entries)), ["bfoo1"])

    def test_ignores_output_that_quotes_the_announcement(self) -> None:
        """Ensure running_commands skips a foreground command whose output merely contains the line."""
        output = 'log.jsonl:"Command running in background with ID: bfoo1."'
        entries = started(
            tool_use_id="toolu_1", command_id="bfoo1", command="grep -r ID log", flagged=False, result=output
        )
        self.assertEqual(running_commands(entries), {})

    def test_ignores_a_foreground_command(self) -> None:
        """Ensure running_commands skips a command that ran in the foreground."""
        entries = [
            {
                "message": {
                    "content": [{"id": "toolu_1", "input": {"command": "ls"}, "name": "Bash", "type": "tool_use"}]
                },
                "type": "assistant",
            }
        ]
        self.assertEqual(running_commands(entries), {})


class IsPruneMarkTest(unittest.TestCase):
    """Test the `is_prune_mark` function."""

    def test_accepts_the_sessions_mark(self) -> None:
        """Ensure is_prune_mark accepts this session's mark path."""
        self.assertTrue(is_prune_mark(f"/tmp/claude/prune_marks/{SESSION_ID}", session_id=SESSION_ID))

    def test_rejects_another_sessions_mark(self) -> None:
        """Ensure is_prune_mark rejects a mark for a different session."""
        self.assertFalse(
            is_prune_mark("/tmp/claude/prune_marks/abcdef12-3456-7890-abcd-ef1234567890", session_id=SESSION_ID)
        )


class WritesPruneMarkTest(unittest.TestCase):
    """Test the `writes_prune_mark` function."""

    def bash_writes(
        self,
        command: str,
    ) -> bool:
        """
        Returns whether a Bash command run from the home folder writes the mark.

        :param command: The Bash command.
        :return: The function's answer.
        """
        return writes_prune_mark(tool_input={"command": command}, cwd="/Users/user", session_id=SESSION_ID)

    def test_counts_a_touch(self) -> None:
        """Ensure a `touch` of the mark counts as writing it."""
        self.assertTrue(self.bash_writes(command=f"touch /tmp/claude/prune_marks/{SESSION_ID}"))

    def test_counts_a_redirect(self) -> None:
        """Ensure a redirect into the mark counts as writing it."""
        self.assertTrue(self.bash_writes(command=f"printf force > /tmp/claude/prune_marks/{SESSION_ID}"))

    def test_counts_a_relative_path_after_cd(self) -> None:
        """Ensure a mark named relative to a `cd` target counts as writing it."""
        self.assertTrue(self.bash_writes(command=f"cd /tmp/claude/prune_marks && touch {SESSION_ID}"))

    def test_skips_a_removal(self) -> None:
        """Ensure deleting the mark never counts, since that takes the close back."""
        self.assertFalse(self.bash_writes(command=f"rm /tmp/claude/prune_marks/{SESSION_ID}"))

    def test_skips_a_read(self) -> None:
        """Ensure reading the mark never counts as writing it."""
        self.assertFalse(self.bash_writes(command=f"cat /tmp/claude/prune_marks/{SESSION_ID}"))

    def test_skips_another_sessions_mark(self) -> None:
        """Ensure a touch of a different session's mark never counts."""
        self.assertFalse(self.bash_writes(command="touch /tmp/claude/prune_marks/abcdef12-3456-7890-abcd-ef1234567890"))

    def test_counts_a_write_tool_call(self) -> None:
        """Ensure a Write call naming the mark counts as writing it."""
        tool_input = {"content": "", "file_path": f"/tmp/claude/prune_marks/{SESSION_ID}"}
        self.assertTrue(writes_prune_mark(tool_input=tool_input, cwd="/Users/user", session_id=SESSION_ID))


class HookContractTest(unittest.TestCase):
    """Test the hook end to end against a transcript file."""

    def run_hook(
        self,
        entries: list[dict[str, Any]],
        tool_name: str,
        tool_input: dict[str, str],
    ) -> str:
        """
        Runs the hook for a tool call after the given transcript.

        :param entries: Transcript entries.
        :param tool_name: Tool the call runs.
        :param tool_input: The call's input.
        :return: The hook's stdout.
        """
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False, encoding="utf-8") as handle:
            for entry in entries:
                handle.write(json.dumps(entry) + "\n")

        payload = {
            "cwd": "/Users/user",
            "session_id": SESSION_ID,
            "tool_input": tool_input,
            "tool_name": tool_name,
            "transcript_path": handle.name,
        }
        try:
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
        finally:
            os.unlink(handle.name)

        return result.stdout

    def test_denies_the_mark_while_a_command_runs(self) -> None:
        """Ensure the hook denies the prune mark while a background command runs."""
        entries = started(
            tool_use_id="toolu_1", command_id="bfoo1", command="php -S localhost:8000", flagged=True, result=None
        )
        tool_input = {"content": "", "file_path": f"/tmp/claude/prune_marks/{SESSION_ID}"}
        output = json.loads(self.run_hook(entries, tool_name="Write", tool_input=tool_input))
        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "deny")
        self.assertIn("bfoo1", output["hookSpecificOutput"]["permissionDecisionReason"])

    def test_denies_a_mark_touched_from_bash(self) -> None:
        """Ensure the hook denies a Bash `touch` of the mark while a background command runs."""
        entries = started(
            tool_use_id="toolu_1", command_id="bfoo1", command="php -S localhost:8000", flagged=True, result=None
        )
        tool_input = {"command": f"touch /tmp/claude/prune_marks/{SESSION_ID}"}
        output = json.loads(self.run_hook(entries, tool_name="Bash", tool_input=tool_input))
        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "deny")

    def test_allows_other_writes(self) -> None:
        """Ensure the hook leaves an ordinary Write alone even while a command runs."""
        entries = started(
            tool_use_id="toolu_1", command_id="bfoo1", command="php -S localhost:8000", flagged=True, result=None
        )
        tool_input = {"content": "", "file_path": "/tmp/claude/notes.md"}
        self.assertEqual(self.run_hook(entries, tool_name="Write", tool_input=tool_input), "")


if __name__ == "__main__":
    unittest.main()
