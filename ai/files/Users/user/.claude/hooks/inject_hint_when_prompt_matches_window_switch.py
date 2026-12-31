"""
Decide whether a prompt reports a window or Space switch, and build the debug recipe for it.

Import-only (no shebang, not executable): `inject_hint_when_prompt_matches.py`
is the hook that calls `window_switch_hint`.

A switch report arrives as a short complaint (it switched again, jumped away,
fix the switching), so the match wants both a switch word and something that
moves (a window, a Space, the screen, "away") in a short prompt. Longer prompts
mention switching in passing (switch to the other branch) and stay quiet.
"""

import re

# Match only prompts this short; a switch report is a quick complaint, not a paragraph.
MAX_PROMPT_WORDS = 25

# Read a prompt this short as a bare report even when it names nothing that moved.
MAX_BARE_REPORT_WORDS = 6

# Match the forms that report a switch on their own, unlike a bare `switch` (switch branches).
BARE_REPORT_WORDS = frozenset(
    {
        "jumped",
        "jumping",
        "switched",
        "switching",
    }
)

# Match the verbs a switch report uses.
SWITCH_WORDS = frozenset(
    {
        "jump",
        "jumped",
        "jumping",
        "jumps",
        "switch",
        "switched",
        "switches",
        "switching",
    }
)

# Match what moved, so `switch branches` or `jump to line 40` stays quiet.
MOVED_THING_WORDS = frozenset(
    {
        "away",
        "desktop",
        "desktops",
        "screen",
        "space",
        "spaces",
        "window",
        "windows",
    }
)

# Split a prompt into lowercase words, dropping punctuation.
WORD_PATTERN = re.compile(r"[a-z']+")

RECIPE = """The prompt reports a window or Space switch. Debug the switch flow without asking for setup:
1. Use the time the prompt gave; otherwise read the most recent lines.
2. Read both logs around then:
   - ~/.cache/claude-state-hook/announce_window_state.log: the Notification hook (announce_window_state.py) raises a waiting session's window, skipping only while the same terminal app is frontmost.
   - ~/.cache/claude-state-hook/follow_closed_full_screen_space.log: ai/claude/follow_closed_full_screen_space.sh plus tools/hammerspoon/follow_closed_full_screen_space.lua; `leave` hops at once on an `x` close, `arm` (from claude_run) waits up to 60s for the Space to vanish, so its hop can land late.
3. Name the mechanism that moved the window (neither log shows it means macOS did), then propose a fix for that cause.
Name Spaces by swipe position (Space #2), never by hs.spaces id."""


def mentions_switch(prompt: str) -> bool:
    """
    Returns whether a prompt reads as a report of a window or Space switch.

    :param prompt: The prompt the user submitted.
    :return: True for a short prompt naming both a switch and what moved, or a terse switch report.
    """
    words = WORD_PATTERN.findall(prompt.lower())
    if not words or len(words) > MAX_PROMPT_WORDS or SWITCH_WORDS.isdisjoint(words):
        return False
    elif not MOVED_THING_WORDS.isdisjoint(words):
        return True
    elif len(words) <= MAX_BARE_REPORT_WORDS:
        # Read a terse report (it switched, fix the switching) as a switch report; only past and -ing forms carry it.
        return not BARE_REPORT_WORDS.isdisjoint(words)
    else:
        return False


def window_switch_hint(prompt: str) -> str | None:
    """
    Returns the debug recipe for a prompt that reports a window or Space switch.

    :param prompt: The prompt the user submitted.
    :return: The recipe, or None for any other prompt.
    """
    if mentions_switch(prompt):
        return RECIPE
    else:
        return None
