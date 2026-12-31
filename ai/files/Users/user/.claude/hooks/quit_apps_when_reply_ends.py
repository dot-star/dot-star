#!/usr/bin/env python3
"""
Quit each app Claude opened for its own use when the reply that opened it ends.

A wrapper that opens an app on a command's behalf (`alias_docker` opening Docker)
first runs this script with `--record` and the app's name, which lists the app
as opened by this session. When the reply stops, the hook quits the listed apps
only, so an app the user opened stays open. Recording is opt-in, since most apps
Claude opens (a browser on a pull request) are opened for the user to look at.

Keeps an app open, and listed for the next stop, while one of the session's
background commands runs or the app's own check says it is in use. Runs at
session end as well, since an interrupted reply never stops. No later stop
follows that one, so it skips the wait for background commands.

Usage:
    Wired in settings.json as a Stop and a SessionEnd hook.
    quit_apps_when_reply_ends.py --record <app_name>

Example:
    quit_apps_when_reply_ends.py --record "Docker"
"""

import json
import os
import subprocess
import sys
from pathlib import Path

from claude_session_dir import claude_session_dir
from deny_prune_mark_while_background_tasks_run_rules import running_commands
from transcript_entries import load_entries

OPENED_APPS_FILE_NAME = "opened_apps"

# Give up on a command that hangs, so it never holds up the end of a reply.
COMMAND_TIMEOUT_SECONDS = 10

# Send the quit without waiting on the app, which may stop to ask about unsaved work.
QUIT_SCRIPT = """
on run argv
    ignoring application responses
        tell application (item 1 of argv) to quit
    end ignoring
end run
"""


def opened_apps_path_for(session_id: object) -> Path | None:
    """
    Returns the file listing the apps a session opened, one name per line.

    :param session_id: Raw session id, or anything else a payload may carry.
    :return: The list in the session's tmp dir, or None without a usable id.
    """
    if not isinstance(session_id, str):
        return None

    session_dir = claude_session_dir(session_id)
    if session_dir is None:
        return None

    return session_dir / OPENED_APPS_FILE_NAME


def has_running_container() -> bool:
    """
    Returns whether any Docker container is running.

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
            timeout=COMMAND_TIMEOUT_SECONDS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return True

    return result.stdout.strip() != ""


# Map an app to the check that tells whether it is still in use; an app without one quits right away.
IN_USE_CHECKS = {
    "Docker": has_running_container,
}


# Map an app to its own quit command, for one the standard macOS quit request breaks.
# Docker runs several processes under one name, so that request can stop its virtual machine alone.
QUIT_COMMANDS = {
    "Docker": [
        "docker",
        "desktop",
        "stop",
        "--detach",
    ],
}


def is_in_use(app_name: str) -> bool:
    """
    Returns whether an app's own check says it is still in use.

    :param app_name: App name as recorded (e.g. "Docker").
    :return: The check's answer, or False for an app without a check.
    """
    check = IN_USE_CHECKS.get(app_name)
    if check is None:
        return False

    return check()


def has_background_command(transcript_path: object) -> bool:
    """
    Returns whether one of the session's background commands still runs.

    :param transcript_path: Session transcript, or anything else a payload may carry.
    :return: True when one does, False without a transcript to read.
    """
    if not isinstance(transcript_path, str):
        return False

    return bool(running_commands(load_entries(transcript_path)))


def quit_app(app_name: str) -> bool:
    """
    Asks an app to quit, without waiting for it to finish.

    :param app_name: App name as macOS knows it (e.g. "Docker").
    :return: False when the request hung, so the caller can try again later.
    """
    command = QUIT_COMMANDS.get(app_name)
    if command is None:
        command = [
            "osascript",
            "-e",
            QUIT_SCRIPT,
            app_name,
        ]

    try:
        subprocess.run(
            command,
            capture_output=True,
            timeout=COMMAND_TIMEOUT_SECONDS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return False

    return True


def record_opening(app_name: str) -> None:
    """
    Lists an app as opened by the current session.

    :param app_name: App name as macOS knows it (e.g. "Docker").
    """
    opened_apps_path = opened_apps_path_for(os.environ.get("CLAUDE_CODE_SESSION_ID"))
    if opened_apps_path is None:
        return

    opened_apps_path.parent.mkdir(parents=True, exist_ok=True)
    with opened_apps_path.open("a") as opened_apps:
        opened_apps.write(f"{app_name}\n")


def quit_apps_opened_here() -> None:
    """Read the hook payload on stdin and quit the apps this session opened and is done with."""
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return

    if not isinstance(payload, dict):
        return

    opened_apps_path = opened_apps_path_for(payload.get("session_id"))
    if opened_apps_path is None:
        return
    elif not opened_apps_path.exists():
        return

    if payload.get("hook_event_name") != "SessionEnd" and has_background_command(payload.get("transcript_path")):
        return

    still_open: list[str] = []
    for app_name in sorted(set(opened_apps_path.read_text().splitlines())):
        if is_in_use(app_name):
            still_open.append(app_name)
        elif not quit_app(app_name):
            still_open.append(app_name)

    if still_open:
        opened_apps_path.write_text("\n".join(still_open) + "\n")
    else:
        opened_apps_path.unlink(missing_ok=True)


def main() -> None:
    """Record an app this session opened, or quit the recorded ones as a hook."""
    if sys.argv[1:2] == ["--record"]:
        record_opening(sys.argv[2])
    else:
        quit_apps_opened_here()


if __name__ == "__main__":
    main()
