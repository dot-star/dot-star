#!/usr/bin/env python3
"""
PostToolUse hook: remind Claude when a tool call that already ran broke one of the user's rules.

Each rule lives in its own `remind_when_tool_call_breaks_rule_*.py` module as a
function taking the payload and returning a reminder, or None to stay silent.
Add a rule by writing that function and listing it in `REMINDERS`.

Usage:
    Wired in settings.json as a PostToolUse hook with a Bash|Edit|Write matcher.
"""

from hook_payload import print_context
from hook_payload import read_payload
from remind_when_tool_call_breaks_rule_screenshots import screenshot_reminder
from remind_when_tool_call_breaks_rule_todo_labels import todo_label_reminder
from remind_when_tool_call_breaks_rule_todo_verbs import todo_verb_reminder

REMINDERS = (
    screenshot_reminder,
    todo_label_reminder,
    todo_verb_reminder,
)


def main() -> None:
    """Read the hook payload on stdin and print every reminder the tool call earned."""
    payload = read_payload()
    if payload is None:
        return

    reminders: list[str] = []
    for find_reminder in REMINDERS:
        reminder = find_reminder(payload)
        if reminder is not None:
            reminders.append(reminder)

    if reminders:
        print_context(event_name="PostToolUse", context="\n\n".join(reminders))


if __name__ == "__main__":
    main()
