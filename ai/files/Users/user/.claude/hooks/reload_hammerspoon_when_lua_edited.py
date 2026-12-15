#!/usr/bin/env python3
"""
Reload Hammerspoon once when a reply that edited a live Lua module ends, and report a failed load.

Runs twice per reply. Before each `Write`/`Edit` of a live module it records the
file in the session's hold, which keeps `reload_on_config_change.lua` from
reloading a half-finished edit. When the reply stops it releases the hold,
reloads, waits for init.lua to finish, then reads the console lines printed
after a marker it writes just before reloading. Silent when the load finished
cleanly; blocks the stop on an error or when the load never finished, so a
broken module never gets reported as done.

Runs the CLI bundled in the app (the `hs` on PATH is a shell wrapper that fails
from a hook). The reload call itself exits 69 ("message port was invalidated"),
since the reload tears down the IPC port it was sent over; that exit is the
normal case.

Usage:
    Wired in settings.json as a PreToolUse hook with a Write|Edit matcher and as a Stop hook.
"""

import json
import os
import subprocess
import sys
import time
import uuid
from pathlib import Path
from typing import Any

from claude_session_dir import claude_session_dir
from reload_hammerspoon_when_lua_edited_rules import HOLD_FILE_NAME
from reload_hammerspoon_when_lua_edited_rules import add_to_hold
from reload_hammerspoon_when_lua_edited_rules import console_lines_after
from reload_hammerspoon_when_lua_edited_rules import is_live_hammerspoon_lua
from reload_hammerspoon_when_lua_edited_rules import load_finished
from reload_hammerspoon_when_lua_edited_rules import reload_report
from reload_hammerspoon_when_lua_edited_rules import take_hold

HAMMERSPOON_CLI = "/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

LIVE_ROOT = os.path.realpath(os.path.expanduser("~/.dot-star/tools/hammerspoon"))

# Wait this long for init.lua to finish; a full load with every module takes a few seconds.
LOAD_TIMEOUT_SECONDS = 8.0

# Poll the console this often while waiting; each read is one IPC round trip.
POLL_INTERVAL_SECONDS = 0.5

# Read this much of the console's tail per poll, enough for one full load's output.
CONSOLE_TAIL_CHARACTERS = 20000


def run_cli(lua: str) -> str | None:
    """
    Runs a Lua snippet through Hammerspoon's CLI.

    :param lua: Lua source for `hs -c`.
    :return: Its stdout, or None when the CLI is missing, hangs or exits nonzero.
    """
    try:
        result = subprocess.run(
            [
                HAMMERSPOON_CLI,
                # Run quiet: Hammerspoon clones its console to non-quiet clients, flooding "already recursing" warnings.
                "-q",
                "-c",
                lua,
            ],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None

    if result.returncode != 0:
        return None

    return result.stdout


def wait_for_reload(marker: str) -> list[str] | None:
    """
    Returns the console lines this reload printed, once it finishes or the wait runs out.

    :param marker: Text written into the console just before the reload.
    :return: The last lines read, or None when the console never answered.
    """
    deadline = time.monotonic() + LOAD_TIMEOUT_SECONDS
    lines: list[str] | None = None
    while time.monotonic() < deadline:
        time.sleep(POLL_INTERVAL_SECONDS)
        console = run_cli(f"return hs.console.getConsole():sub(-{CONSOLE_TAIL_CHARACTERS})")
        if console is None:
            continue

        lines = console_lines_after(console, marker=marker)
        if load_finished(lines):
            return lines

    return lines


def hold_path_for(payload: dict[str, Any]) -> Path | None:
    """
    Returns the session's hold file, or None when the payload names no session.

    :param payload: Hook payload parsed from stdin (any JSON object).
    :return: The hold file in the session's tmp dir.
    """
    session_id = payload.get("session_id")
    if not isinstance(session_id, str):
        return None

    session_dir = claude_session_dir(session_id)
    if session_dir is None:
        return None

    return session_dir / HOLD_FILE_NAME


def hold_for_edit(
    payload: dict[str, Any],
    hold_path: Path,
) -> None:
    """
    Records a live Lua edit in the session's hold, before the edit lands.

    :param payload: PreToolUse payload parsed from stdin (any JSON object).
    :param hold_path: The session's hold file.
    """
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str) or not is_live_hammerspoon_lua(file_path, live_root=LIVE_ROOT):
        return

    add_to_hold(hold_path=hold_path, file_path=file_path)


def reload_on_stop(hold_path: Path) -> None:
    """
    Releases the session's hold, reloads Hammerspoon and blocks the stop when the load failed.

    :param hold_path: The session's hold file.
    """
    held = take_hold(hold_path)
    if held is None:
        return

    if not os.access(HAMMERSPOON_CLI, os.X_OK):
        return

    marker = f"claude-reload-{uuid.uuid4().hex}"
    run_cli(f'hs.console.printStyledtext("{marker}")')
    run_cli("hs.reload()")
    reason = reload_report(file_paths=held, lines=wait_for_reload(marker=marker))
    if reason is None:
        return

    json.dump(
        {
            "decision": "block",
            "reason": reason,
        },
        sys.stdout,
        separators=(",", ":"),
    )


def main() -> None:
    """Read the hook payload on stdin, then hold for a live Lua edit or reload when the reply stops."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    hold_path = hold_path_for(payload)
    if hold_path is None:
        return

    event = payload.get("hook_event_name")
    if event == "PreToolUse":
        hold_for_edit(payload=payload, hold_path=hold_path)
    elif event == "Stop":
        reload_on_stop(hold_path=hold_path)


if __name__ == "__main__":
    main()
