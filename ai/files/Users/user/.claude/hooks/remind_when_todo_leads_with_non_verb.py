#!/usr/bin/env python3
"""
PostToolUse hook: remind Claude when an edit adds a TODO that doesn't lead with a verb.

Reads the text before and after the edit from the payload and hands it to
`remind_when_todo_leads_with_non_verb_rules.py`, which judges each added TODO.
Silent unless a TODO the edit added gets flagged.

Usage:
    Wired in settings.json as a PostToolUse hook with a Write|Edit matcher.
"""

import json
import sys
from typing import Any

from remind_when_todo_leads_with_non_verb_rules import build_reminder
from remind_when_todo_leads_with_non_verb_rules import flagged_todos


def edit_texts(payload: dict[str, Any]) -> tuple[str, str, str] | None:
    """
    Returns the edited path and its text before and after, as far as the edit shows them.

    An Edit compares its old and new strings, so only the lines it touched count.
    A Write compares the file it overwrote, or nothing for a new file.

    :param payload: Hook payload.
    :return: Path, text before and text after, or None for any other tool.
    """
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return None

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str):
        return None

    tool_name = payload.get("tool_name")
    if tool_name == "Edit":
        old_string = tool_input.get("old_string")
        new_string = tool_input.get("new_string")
        if not isinstance(old_string, str) or not isinstance(new_string, str):
            return None

        return file_path, old_string, new_string
    elif tool_name == "Write":
        content = tool_input.get("content")
        if not isinstance(content, str):
            return None

        tool_response = payload.get("tool_response")
        original = tool_response.get("originalFile") if isinstance(tool_response, dict) else None
        return file_path, original if isinstance(original, str) else "", content
    else:
        return None


def main() -> None:
    """Read the hook payload on stdin and print a reminder when an added TODO leads with a non-verb."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    texts = edit_texts(payload)
    if texts is None:
        return

    file_path, before, after = texts
    flagged = flagged_todos(file_path=file_path, before=before, after=after)
    if not flagged:
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": build_reminder(file_path=file_path, flagged=flagged),
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
