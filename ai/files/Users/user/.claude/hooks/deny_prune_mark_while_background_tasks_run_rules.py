"""
Decide whether a session marking itself for prune still has background commands running.

Import-only (no shebang, not executable): `deny_prune_mark_while_background_tasks_run.py`
is the hook that reads the payload and prints the decision.

A `run_in_background` Bash command the session never stopped keeps Claude
Code's daemon alive after the session closes, and an upgrade later adopts the
orphan instead of reaping it. The prune mark is the session's last act before
closing, so it is the last moment the session can still stop what it started.

A command counts as running from the result that announced its id until a
task notification reports it finished or a stop tool names it.
"""

import json
import os
import re
from typing import Any

from block_rule_breaking_tool_calls_parse import SimpleCommand
from block_rule_breaking_tool_calls_parse import parse_command
from block_rule_breaking_tool_calls_rules import paths_written_by_simple
from block_rule_breaking_tool_calls_rules import split_program
from block_rule_breaking_tool_calls_rules import walk_commands
from transcript_entries import tool_result_texts
from transcript_entries import tool_uses

PRUNE_MARKS_DIR = "/tmp/claude/prune_marks"

# Read the id Claude Code announces when a command moves to the background.
BACKGROUND_ID_PATTERN = re.compile(r"Command running in background with ID: ([A-Za-z0-9_-]+)")

# Read a task notification's id and final status, even when the entry escapes its newlines.
NOTIFICATION_PATTERN = re.compile(r"<task-id>([A-Za-z0-9_-]+)</task-id>.*?<status>([a-z_]+)</status>", re.DOTALL)

# Read these tools' inputs for the id of the background command they stop.
STOP_TOOL_ID_FIELDS = {
    "KillBash": "shell_id",
    "KillShell": "shell_id",
    "TaskStop": "task_id",
}

# Skip these entry types when reading notifications; the assistant's own commands may quote an id.
NOTIFICATION_SKIPPED_TYPES = frozenset(
    {
        "assistant",
    }
)

# Let these programs touch the mark: deleting it is how a session takes its close back.
REMOVING_PROGRAMS = frozenset(
    {
        "rm",
        "unlink",
    }
)


def is_prune_mark(
    file_path: str,
    session_id: str,
) -> bool:
    """
    Returns whether a written file is this session's prune mark.

    :param file_path: Path the Write targets.
    :param session_id: The session's full id.
    :return: True for `/tmp/claude/prune_marks/<session_id>`, however `/tmp` is spelled.
    """
    expected = os.path.realpath(os.path.join(PRUNE_MARKS_DIR, session_id))
    return os.path.realpath(file_path) == expected


def writes_prune_mark(
    tool_input: dict[str, Any],
    cwd: object,
    session_id: str,
) -> bool:
    """
    Returns whether a Write, Edit or Bash call writes this session's prune mark.

    :param tool_input: The tool call's input.
    :param cwd: Directory a Bash command runs in, from the hook payload.
    :param session_id: The session's full id.
    :return: True when the call writes `/tmp/claude/prune_marks/<session_id>`.
    """
    command = tool_input.get("command")
    file_path = tool_input.get("file_path")
    if isinstance(command, str) and isinstance(cwd, str):
        return bash_writes_prune_mark(command=command, cwd=cwd, session_id=session_id)
    elif isinstance(file_path, str):
        return is_prune_mark(file_path, session_id=session_id)
    else:
        return False


def bash_writes_prune_mark(
    command: str,
    cwd: str,
    session_id: str,
) -> bool:
    """
    Returns whether a Bash command writes this session's prune mark (`touch`, a redirect, `tee`).

    :param command: The Bash command.
    :param cwd: Directory the command starts in.
    :param session_id: The session's full id.
    :return: True when any simple command in it writes the mark, a removal aside.
    """
    parsed = parse_command(command=command)
    if parsed is None:
        return False

    for simple, directory in walk_commands(parsed=parsed, cwd=cwd):
        if removes_files(simple=simple):
            continue
        for path in paths_written_by_simple(simple=simple, parsed=parsed, directory=directory):
            if is_prune_mark(path, session_id=session_id):
                return True

    return False


def removes_files(simple: SimpleCommand) -> bool:
    """
    Returns whether a simple command runs a program that deletes files.

    :param simple: Simple command, chain variables already expanded.
    :return: True for `rm` and `unlink`.
    """
    invocation = split_program(simple=simple)
    if invocation is None:
        return False
    else:
        return invocation.program in REMOVING_PROGRAMS


def started_commands(entries: list[dict[str, Any]]) -> dict[str, str]:
    """
    Returns each background command the session started, keyed by its id.

    :param entries: Transcript entries.
    :return: Map of background id to the command that started it.
    """
    results = tool_result_texts(entries)
    started: dict[str, str] = {}
    for use in tool_uses(entries):
        tool_input = use.get("input")
        if use.get("name") != "Bash" or not isinstance(tool_input, dict):
            continue

        # Trust the result over the input flag, since a command can move to the background without
        # asking for it. Anchor at the start, so a foreground command's output quoting the line is skipped.
        match = BACKGROUND_ID_PATTERN.match(results.get(use.get("id", ""), "").lstrip())
        if match is not None:
            started[match.group(1)] = str(tool_input.get("command", ""))

    return started


def finished_ids(entries: list[dict[str, Any]]) -> set[str]:
    """
    Returns the ids of background commands a notification reported finished or a stop tool named.

    :param entries: Transcript entries.
    :return: Ids no longer running.
    """
    finished: set[str] = set()
    for entry in entries:
        if entry.get("type") in NOTIFICATION_SKIPPED_TYPES:
            continue

        for match in NOTIFICATION_PATTERN.finditer(json.dumps(entry)):
            if match.group(2) != "running":
                finished.add(match.group(1))

    for use in tool_uses(entries):
        field = STOP_TOOL_ID_FIELDS.get(str(use.get("name")))
        tool_input = use.get("input")
        if field is None or not isinstance(tool_input, dict):
            continue

        stopped_id = tool_input.get(field)
        if isinstance(stopped_id, str):
            finished.add(stopped_id)

    return finished


def running_commands(entries: list[dict[str, Any]]) -> dict[str, str]:
    """
    Returns the background commands still running, keyed by id.

    :param entries: Transcript entries.
    :return: Map of background id to its command.
    """
    finished = finished_ids(entries)
    running: dict[str, str] = {}
    for command_id, command in started_commands(entries).items():
        if command_id not in finished:
            running[command_id] = command

    return running


def build_reason(running: dict[str, str]) -> str:
    """
    Builds the deny reason listing each command still running.

    :param running: Map of background id to its command.
    :return: Reason text for Claude.
    """
    lines = ["Stop every background command this session started before writing the prune mark:"]
    for command_id, command in running.items():
        first_line = command.splitlines()[0] if command else ""
        lines.append(f"- {command_id}: {first_line}")

    lines.append(
        "Stop each with TaskStop, name it in the recap, then write the mark again. "
        "An unstopped one keeps Claude Code's daemon running after the session closes."
    )
    return "\n".join(lines)
