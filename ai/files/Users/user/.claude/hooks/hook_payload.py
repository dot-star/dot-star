"""
Read a hook's payload from stdin and answer it with context.

Import-only (no shebang, not executable): hooks that hand Claude a note share
these, so each one holds only its own rule.
"""

import json
import sys
from typing import Any


def read_payload() -> dict[str, Any] | None:
    """
    Returns the hook payload on stdin.

    :return: The parsed payload, or None when stdin holds no JSON object.
    """
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return None

    if isinstance(payload, dict):
        return payload
    else:
        return None


def original_file(payload: dict[str, Any]) -> str:
    """
    Returns the file's contents before a Write replaced them.

    :param payload: PostToolUse payload.
    :return: The earlier contents, empty for a new file.
    """
    tool_response = payload.get("tool_response")
    if not isinstance(tool_response, dict):
        return ""

    original = tool_response.get("originalFile")
    if isinstance(original, str):
        return original
    else:
        return ""


def print_context(
    event_name: str,
    context: str,
) -> None:
    """
    Prints the hook output that hands Claude a note.

    :param event_name: Event the hook answers (e.g. "PostToolUse").
    :param context: Text Claude reads.
    """
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": event_name,
                "additionalContext": context,
            },
        },
        sys.stdout,
        separators=(",", ":"),
    )
