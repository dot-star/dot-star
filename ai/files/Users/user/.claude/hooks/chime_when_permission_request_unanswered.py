#!/usr/bin/env python3
"""
PermissionRequest hook: chime while a permission prompt waits on the user, on the timing in use.

Claude Code's own `permission_prompt` notification comes several seconds after
the prompt, so this chimes on its own schedule (see `set_blocked_chime_timing.py`)
and claims the prompt, which keeps `chime_when_waiting_on_user_by_urgency.py`
from chiming for it again.

Wired as `async` in settings.json, so the wait never holds up the prompt.

A prompt counts as answered once its tool finishes, since no event fires on the
approval itself; a slow command approved right away can still chime.
"""

import time
import uuid

from announce_window_state_models import Session
from announce_window_state_records import claim_prompt_chimes
from announce_window_state_records import holds_prompt_chimes
from chime_when_waiting_on_user_by_urgency import BLOCKED_CHIME
from chime_when_waiting_on_user_by_urgency import play_chime
from hook_payload import read_payload
from set_blocked_chime_timing import TIMINGS
from set_blocked_chime_timing import read_timing


def main() -> None:
    """Read the hook payload on stdin and chime at each scheduled time its prompt is still open."""
    event = read_payload() or {}
    session = Session(id=event.get("session_id", ""))

    if not session.id:
        return

    claim = uuid.uuid4().hex
    started_at = time.monotonic()
    claim_prompt_chimes(session=session, event=event, claim=claim)

    for chime_time in TIMINGS[read_timing()]:
        # Measure from the request, since an earlier chime takes time to play.
        elapsed = time.monotonic() - started_at
        time.sleep(max(0, chime_time - elapsed))

        if not holds_prompt_chimes(session=session, event=event, claim=claim):
            return

        play_chime(chime=BLOCKED_CHIME)


if __name__ == "__main__":
    main()
