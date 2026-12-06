#!/usr/bin/env python3
"""
UserPromptSubmit hook: hand the window-switch debug recipe to a prompt that reports a switch.

A short complaint about a window or Space switch means: read both switch logs
near that time and name the mechanism before proposing a fix.
`inject_switch_debug_recipe_when_switch_mentioned_rules.py` decides.

Usage:
    Wired in settings.json as a UserPromptSubmit hook.
"""

import json
import sys

from inject_switch_debug_recipe_when_switch_mentioned_rules import RECIPE
from inject_switch_debug_recipe_when_switch_mentioned_rules import mentions_switch


def main() -> None:
    """Read the hook payload on stdin and inject the recipe when the prompt reports a switch."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    prompt = payload.get("prompt")
    if not isinstance(prompt, str) or not mentions_switch(prompt):
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "UserPromptSubmit",
                "additionalContext": RECIPE,
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
