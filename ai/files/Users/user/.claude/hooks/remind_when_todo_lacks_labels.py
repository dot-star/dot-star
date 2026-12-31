#!/usr/bin/env python3
"""
PostToolUse hook: remind Claude when an edit leaves a todo without its labels.

Every `- [ ]` entry in a `todo.md` carries a priority (`P#`) and a severity
(`S#`), per `ai/contexts/todo-banking.md`. Flag an entry the edit added or
stripped of a label while its context is still fresh. Stay silent on one that
was already unlabeled; `inject_open_todos.py` counts those at session start.

`find_unlabeled_entries` in that hook decides what counts, so both agree.

Usage:
    Wired in settings.json as a PostToolUse hook with a Write|Edit matcher.
"""

import json
import os
import sys
from collections.abc import Iterable
from typing import Any

from inject_open_todos import TODO_FILE_NAME
from inject_open_todos import Entry
from inject_open_todos import find_unlabeled_entries
from inject_open_todos import shorten


def text_before_edit(
    payload: dict[str, Any],
    after: str,
) -> str | None:
    """
    Rebuilds the file as it read before the edit.

    An Edit's strings hold only the lines it touched, so undo it on the whole
    file: an entry's labels can sit outside those lines.

    :param payload: Hook payload (parsed JSON).
    :param after: The file's contents after the edit.
    :return: The earlier contents (empty for a new file), or None when they can't be rebuilt.
    """
    tool_input = payload["tool_input"]
    if payload.get("tool_name") == "Write":
        tool_response = payload.get("tool_response")
        original = tool_response.get("originalFile") if isinstance(tool_response, dict) else None
        return original if isinstance(original, str) else ""
    elif payload.get("tool_name") != "Edit":
        return None

    old_string = tool_input.get("old_string")
    new_string = tool_input.get("new_string")
    if not isinstance(old_string, str):
        return None
    elif not isinstance(new_string, str):
        return None
    elif new_string == "":
        # Skip a pure deletion: nothing in the file marks where the text was.
        return None
    elif tool_input.get("replace_all"):
        return after.replace(new_string, old_string)
    else:
        return after.replace(new_string, old_string, 1)


def newly_unlabeled(
    path: str,
    before: str,
    after: str,
) -> list[Entry]:
    """
    Finds the entries an edit left unlabeled that weren't already.

    :param path: The edited file.
    :param before: Contents before the edit.
    :param after: Contents after the edit.
    :return: Entries missing a label only since the edit, in file order.
    """
    heads_before: set[str] = set()
    for entry in find_unlabeled_entries(path=path, text=before):
        heads_before.add(entry.head)
    added: list[Entry] = []
    for entry in find_unlabeled_entries(path=path, text=after):
        if entry.head in heads_before:
            continue
        added.append(entry)
    return added


def build_reminder(
    path: str,
    entries: Iterable[Entry],
) -> str:
    """
    Builds the reminder naming each entry left unlabeled.

    :param path: The edited file.
    :param entries: Entries from `newly_unlabeled`.
    :return: Context text for Claude.
    """
    lines = [f"Todo labels: the edit to {path} left entries missing a `P#` or `S#` line:"]
    for entry in entries:
        lines.append(f"- line {entry.line}: {shorten(entry.head)}")
    lines.append(
        "End each entry with both labels, one per line, per the label rule in "
        "`~/.dot-star/ai/contexts/todo-banking.md`."
        ""
    )
    return "\n".join(lines)


def main() -> None:
    """Reads the hook payload and prints a reminder when the edit left a todo unlabeled."""
    try:
        payload: dict[str, Any] = json.load(sys.stdin)
    except json.JSONDecodeError:
        return
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return
    path = tool_input.get("file_path")
    if not isinstance(path, str):
        return
    elif os.path.basename(path) != TODO_FILE_NAME:
        return
    elif not os.path.isfile(path):
        return

    with open(path, encoding="utf-8") as todo_file:
        after = todo_file.read()
    before = text_before_edit(payload=payload, after=after)
    if before is None:
        return
    entries = newly_unlabeled(path=path, before=before, after=after)
    if not entries:
        return
    reminder = build_reminder(path=path, entries=entries)
    output = {
        "hookSpecificOutput": {
            "hookEventName": "PostToolUse",
            "additionalContext": reminder,
        },
    }
    print(json.dumps(output))


if __name__ == "__main__":
    main()
