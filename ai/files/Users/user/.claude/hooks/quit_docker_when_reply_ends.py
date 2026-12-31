#!/usr/bin/env python3
"""
Quit Docker Desktop when the reply that opened it ends, so a test run in a container leaves nothing open.

`alias_docker` opens Docker Desktop when a command needs it. In a Claude session
it first runs this script with `--record`, which marks the session as the one
that opened it. When the reply stops, the hook quits Docker for a marked session
only, so a Docker the user opened stays open.

Keeps Docker open while a container or one of the session's background commands
still runs (an image may be downloading before its container exists). The mark
stays too, so the next stop tries again. Runs at session end as well, since an
interrupted reply never stops.

Usage:
    Wired in settings.json as a Stop and a SessionEnd hook.
    quit_docker_when_reply_ends.py --record
"""

import json
import os
import subprocess
import sys
from pathlib import Path

from claude_session_dir import claude_session_dir
from deny_prune_mark_while_background_tasks_run_rules import running_commands
from transcript_entries import load_entries

MARK_FILE_NAME = "opened_docker"

# Give up on a Docker command that hangs, so it never holds up the end of a reply.
DOCKER_TIMEOUT_SECONDS = 10


def mark_path_for(session_id: object) -> Path | None:
    """
    Returns the file marking a session as the one that opened Docker.

    :param session_id: Raw session id, or anything else a payload may carry.
    :return: The mark in the session's tmp dir, or None without a usable id.
    """
    if not isinstance(session_id, str):
        return None

    session_dir = claude_session_dir(session_id)
    if session_dir is None:
        return None

    return session_dir / MARK_FILE_NAME


def has_running_container() -> bool:
    """
    Returns whether any container is running.

    :return: True when one is, or when Docker is too busy to say; False when Docker isn't answering at all.
    """
    try:
        result = subprocess.run(
            [
                "docker",
                "ps",
                "--quiet",
            ],
            capture_output=True,
            text=True,
            timeout=DOCKER_TIMEOUT_SECONDS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return True

    return result.stdout.strip() != ""


def quit_docker() -> None:
    """Ask Docker Desktop to quit, without waiting for it to finish."""
    subprocess.run(
        [
            "docker",
            "desktop",
            "stop",
            "--detach",
        ],
        capture_output=True,
        timeout=DOCKER_TIMEOUT_SECONDS,
        check=False,
    )


def record_opening() -> None:
    """Mark the current session as the one that opened Docker."""
    mark_path = mark_path_for(os.environ.get("CLAUDE_CODE_SESSION_ID"))
    if mark_path is None:
        return

    mark_path.parent.mkdir(parents=True, exist_ok=True)
    mark_path.touch()


def quit_if_opened_here() -> None:
    """Read the hook payload on stdin and quit Docker when this session opened it and is done with it."""
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return

    if not isinstance(payload, dict):
        return

    mark_path = mark_path_for(payload.get("session_id"))
    if mark_path is None:
        return
    elif not mark_path.exists():
        return

    transcript_path = payload.get("transcript_path")
    if isinstance(transcript_path, str) and running_commands(load_entries(transcript_path)):
        return
    elif has_running_container():
        return

    quit_docker()
    mark_path.unlink(missing_ok=True)


def main() -> None:
    """Record that this session opened Docker, or quit Docker as a hook."""
    if sys.argv[1:] == ["--record"]:
        record_opening()
    else:
        quit_if_opened_here()


if __name__ == "__main__":
    main()
