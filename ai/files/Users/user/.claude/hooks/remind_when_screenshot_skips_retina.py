#!/usr/bin/env python3
"""
PostToolUse hook: remind Claude when a screenshot script would capture at less than Retina quality.

Checks the text the tool call wrote or ran: a Write's content, an Edit's new text
(judged against the whole file after the edit, since the viewport may sit
outside the edited lines), or a Bash command. Silent unless the text drives a
headless browser to take a screenshot and
`remind_when_screenshot_skips_retina_rules.py` finds an issue.

Usage:
    Wired in settings.json as a PostToolUse hook with a Bash|Edit|Write matcher.
"""

import json
import os
import sys
from typing import Any

from remind_when_screenshot_skips_retina_rules import build_reminder
from remind_when_screenshot_skips_retina_rules import screenshot_issues
from remind_when_screenshot_skips_retina_rules import touches_capture


def checked_text(payload: dict[str, Any]) -> tuple[str, str] | None:
    """
    Returns where the checked text came from and the text itself.

    :param payload: Hook payload.
    :return: Source label and text, or None when the call carries nothing to check.
    """
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return None

    tool_name = payload.get("tool_name")
    if tool_name == "Bash":
        command = tool_input.get("command")
        return ("the command", command) if isinstance(command, str) else None
    elif tool_name == "Write":
        file_path = tool_input.get("file_path")
        content = tool_input.get("content")
        if not isinstance(file_path, str) or not isinstance(content, str):
            return None

        return file_path, content
    elif tool_name == "Edit":
        file_path = tool_input.get("file_path")
        new_string = tool_input.get("new_string")
        if not isinstance(file_path, str) or not isinstance(new_string, str):
            return None

        # Skip an edit that leaves the capture code alone, so fixing other code in the script stays quiet.
        if not touches_capture(new_string):
            return None

        try:
            with open(os.path.expanduser(file_path), encoding="utf-8") as handle:
                return file_path, handle.read()
        except (OSError, UnicodeDecodeError):
            return None
    else:
        return None


def main() -> None:
    """Read the hook payload on stdin and print a reminder when a screenshot script loses quality."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    checked = checked_text(payload)
    if checked is None:
        return

    source, text = checked
    issues = screenshot_issues(text)
    if not issues:
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": build_reminder(source=source, issues=issues),
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
