#!/usr/bin/env python3
"""
Chime for a Notification event, louder when Claude is blocked on the user's answer.

Blocked means the notification turns the session's page dot red (a "decision" in
`NOTIFICATION_STATES`), so the sound and the dot always agree. Any other
notification (e.g. the idle notice) gets the ordinary chime.

Stays quiet for a permission prompt `chime_when_permission_request_unanswered.py`
already handles, since Claude Code sends that prompt's notification later.

`alert_when_waiting_on_user_to_answer.sh` runs this with the hook payload on stdin.
"""

import subprocess
from pathlib import Path
from typing import Any

from announce_window_state_models import Session
from announce_window_state_records import NOTIFICATION_STATES
from announce_window_state_records import has_claimed_prompt
from hook_payload import read_payload

PLAY_CHIME = Path(__file__).resolve().parent / "play_chime_unless_recent.py"

BLOCKED_CHIME = [
    "Submarine",
    "--times",
    "2",
    "--volume",
    "2",
    "--urgent",
]
ORDINARY_CHIME = ["Glass"]


def chime_for(notification_type: str) -> list[str]:
    """
    Returns the chime a notification gets, as `play_chime_unless_recent.py` arguments.

    :param notification_type: The payload's `notification_type` (e.g. "permission_prompt").
    :return: Arguments naming the sound and how to play it.
    """
    if NOTIFICATION_STATES.get(notification_type) == "decision":
        return BLOCKED_CHIME

    return ORDINARY_CHIME


def chimed_by_request(event: dict[str, Any]) -> bool:
    """
    Returns whether the notification repeats a permission prompt its request hook chimes for.

    :param event: Notification hook payload.
    :return: True when another chime would announce the same prompt twice.
    """
    if event.get("notification_type") != "permission_prompt":
        return False

    return has_claimed_prompt(session=Session(id=event.get("session_id", "")))


def play_chime(chime: list[str]) -> None:
    """
    Play a chime, unless a recent one covers it.

    :param chime: Arguments for `play_chime_unless_recent.py` (e.g. `BLOCKED_CHIME`).
    """
    subprocess.run(args=[str(PLAY_CHIME), *chime], check=False)


def main() -> None:
    """Read the hook payload on stdin and play the chime it calls for."""
    event = read_payload() or {}

    if chimed_by_request(event=event):
        return

    play_chime(chime=chime_for(notification_type=event.get("notification_type", "")))


if __name__ == "__main__":
    main()
