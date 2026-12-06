#!/usr/bin/env python3
"""
PreToolUse hook: deny writing the session's prune mark while its background commands still run.

The prune mark closes the session at the end of the reply, so it is the last
point where the session can still stop the `run_in_background` commands it
started. Denying the write sends Claude back to stop them, then write the mark
again. `deny_prune_mark_while_background_tasks_run_rules.py` decides.

A bare `x` closed by `exit_session_when_close_reply_submitted.sh` never reaches
the model, so it skips this check.

Usage:
    Wired in settings.json as a PreToolUse hook with a Write matcher.
"""

import json
import sys

from deny_prune_mark_while_background_tasks_run_rules import build_reason
from deny_prune_mark_while_background_tasks_run_rules import is_prune_mark
from deny_prune_mark_while_background_tasks_run_rules import running_commands
from transcript_entries import load_entries


def main() -> None:
    """Read the hook payload on stdin and deny the prune mark while background commands run."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    tool_input = payload.get("tool_input")
    session_id = payload.get("session_id")
    transcript_path = payload.get("transcript_path")
    if not isinstance(tool_input, dict) or not isinstance(session_id, str) or not isinstance(transcript_path, str):
        return

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str) or not is_prune_mark(file_path, session_id=session_id):
        return

    running = running_commands(load_entries(transcript_path))
    if not running:
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": build_reason(running),
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
