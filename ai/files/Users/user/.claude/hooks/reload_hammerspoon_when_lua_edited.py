#!/usr/bin/env python3
"""
PostToolUse hook: reload Hammerspoon after an edit to a live Lua module and report a failed load.

Runs the CLI bundled in the app (the `hs` on PATH is a shell wrapper that fails
from a hook), waits for init.lua to finish, then reads the console lines printed
after a marker it writes just before reloading. Silent when the load finished cleanly; speaks on an error or
when the load never finished, so a broken module never gets reported as done.

The reload call itself exits 69 ("message port was invalidated"), since the
reload tears down the IPC port it was sent over; that exit is the normal case.

Usage:
    Wired in settings.json as a PostToolUse hook with a Write|Edit matcher.
"""

import json
import os
import subprocess
import sys
import time
import uuid

from reload_hammerspoon_when_lua_edited_rules import console_lines_after
from reload_hammerspoon_when_lua_edited_rules import is_live_hammerspoon_lua
from reload_hammerspoon_when_lua_edited_rules import load_finished
from reload_hammerspoon_when_lua_edited_rules import reload_report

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


def main() -> None:
    """Read the hook payload on stdin, reload Hammerspoon for a live Lua edit and report errors."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str) or not is_live_hammerspoon_lua(file_path, live_root=LIVE_ROOT):
        return

    if not os.access(HAMMERSPOON_CLI, os.X_OK):
        return

    marker = f"claude-reload-{uuid.uuid4().hex}"
    run_cli(f'hs.console.printStyledtext("{marker}")')
    run_cli("hs.reload()")
    context = reload_report(file_path=file_path, lines=wait_for_reload(marker=marker))
    if context is None:
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": context,
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
