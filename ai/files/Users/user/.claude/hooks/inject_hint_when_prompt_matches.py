#!/usr/bin/env python3
"""
UserPromptSubmit hook: tell Claude how to read a prompt that matches a known pattern.

Each pattern lives in its own `inject_hint_when_prompt_matches_*.py` module as a
function taking the prompt and returning a hint, or None to stay silent. Add a
pattern by writing that function and listing it in `HINTS`.

Usage:
    Wired in settings.json as a UserPromptSubmit hook.
"""

from hook_payload import print_context
from hook_payload import read_payload
from inject_hint_when_prompt_matches_run_link import run_link_hint
from inject_hint_when_prompt_matches_window_switch import window_switch_hint

HINTS = (
    run_link_hint,
    window_switch_hint,
)


def main() -> None:
    """Read the hook payload on stdin and print every hint the prompt matches."""
    payload = read_payload()
    if payload is None:
        return

    prompt = payload.get("prompt")
    if not isinstance(prompt, str):
        return

    hints: list[str] = []
    for find_hint in HINTS:
        hint = find_hint(prompt)
        if hint is not None:
            hints.append(hint)

    if hints:
        print_context(event_name="UserPromptSubmit", context="\n\n".join(hints))


if __name__ == "__main__":
    main()
