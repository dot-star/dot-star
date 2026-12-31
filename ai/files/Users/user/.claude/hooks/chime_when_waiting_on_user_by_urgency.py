#!/usr/bin/env python3
"""
Chime for a Notification event, louder when Claude is blocked on the user's answer.

Blocked means the notification turns the session's page dot red (a "decision" in
`NOTIFICATION_STATES`), so the sound and the dot always agree. Any other
notification (e.g. the idle notice) gets the ordinary chime.

`alert_when_waiting_on_user_to_answer.sh` runs this with the hook payload on stdin.
"""

import subprocess
from pathlib import Path

from announce_window_state_records import NOTIFICATION_STATES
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


def main() -> None:
    """Read the hook payload on stdin and play the chime it calls for."""
    payload = read_payload() or {}
    chime = chime_for(notification_type=payload.get("notification_type", ""))
    subprocess.run(args=[str(PLAY_CHIME), *chime], check=False)


if __name__ == "__main__":
    main()
