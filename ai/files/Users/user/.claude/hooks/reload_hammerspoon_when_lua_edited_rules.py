"""
Decide when a Lua edit needs a Hammerspoon reload and which console lines report a failed load.

Import-only (no shebang, not executable): `reload_hammerspoon_when_lua_edited.py`
is the hook that runs the reload and reads the console.

Hammerspoon loads the live dot-star tree, so only an edit there changes what it
runs; an edit in a worktree copy reaches it only once landed. The console keeps
every line across reloads, each stamped to the second, so the lines from this
reload are the ones stamped at or after it started.
"""

import os
import re

# Match the timestamp Hammerspoon stamps on each console line.
CONSOLE_STAMP_PATTERN = re.compile(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}): ")

# Format a moment the way the console stamps it, in local time; stamps in this shape sort as text.
CONSOLE_STAMP_FORMAT = "%Y-%m-%d %H:%M:%S"

# Recognize the line Hammerspoon prints once init.lua finishes loading.
LOAD_FINISHED_LINE = "-- Done."

# Flag a line carrying a marker a failed load or a runtime error prints.
ERROR_MARKERS = (
    "*** ERROR",
    "LuaSkin: ",
    "stack traceback",
)

# Flag a line naming a Lua source location, the shape of a Lua error message.
LUA_ERROR_LOCATION_PATTERN = re.compile(r"\.lua:\d+: ")


def is_live_hammerspoon_lua(
    file_path: str,
    live_root: str,
) -> bool:
    """
    Returns whether an edited file is a Lua module Hammerspoon loads.

    :param file_path: Path the edit landed in.
    :param live_root: Resolved path of the live `tools/hammerspoon/` directory.
    :return: True for a `.lua` file under the live directory.
    """
    if not file_path.endswith(".lua"):
        return False

    resolved = os.path.realpath(file_path)
    return resolved.startswith(live_root.rstrip("/") + "/")


def console_lines_since(
    console: str,
    started: str,
) -> list[str]:
    """
    Returns the console lines stamped at or after a moment.

    An unstamped line (a traceback's continuation) belongs to the stamped line above it.

    :param console: Console text, oldest line first.
    :param started: Moment the reload began, formatted with `CONSOLE_STAMP_FORMAT`.
    :return: Lines from that moment on.
    """
    kept: list[str] = []
    keeping = False
    for line in console.splitlines():
        match = CONSOLE_STAMP_PATTERN.match(line)
        if match is not None:
            keeping = match.group(1) >= started

        if keeping:
            kept.append(line)

    return kept


def error_lines(lines: list[str]) -> list[str]:
    """
    Returns the lines that report an error.

    :param lines: Console lines.
    :return: Lines carrying an error marker.
    """
    errors: list[str] = []
    for line in lines:
        if any(marker in line for marker in ERROR_MARKERS) or LUA_ERROR_LOCATION_PATTERN.search(line):
            errors.append(line)

    return errors


def load_finished(lines: list[str]) -> bool:
    """
    Returns whether the console shows the reload finished, cleanly or not.

    :param lines: Console lines since the reload began.
    :return: True once init.lua reported done or an error appeared.
    """
    for line in lines:
        if line.endswith(LOAD_FINISHED_LINE):
            return True

    return bool(error_lines(lines))


def build_context(
    file_path: str,
    errors: list[str],
) -> str:
    """
    Builds the report for a reload whose console shows errors.

    :param file_path: Lua file whose edit triggered the reload.
    :param errors: Console lines carrying an error marker.
    :return: Context text for Claude.
    """
    lines = [f"Hammerspoon reloaded after the edit to {file_path}, and its console reports errors:"]
    lines.extend(errors)
    lines.append("Fix the error before reporting the change; the module may not have loaded.")
    return "\n".join(lines)


def reload_report(
    file_path: str,
    lines: list[str] | None,
) -> str | None:
    """
    Decides what to tell Claude about a reload from the console lines it printed.

    Errors win over everything else, since a failed init.lua never prints its
    finish line. A load that never finished is unconfirmed rather than clean, so
    a hang or a slow load never passes as success.

    :param file_path: Lua file whose edit triggered the reload.
    :param lines: Console lines since the reload, or None when the console never answered.
    :return: Context text for Claude, or None when the load finished cleanly.
    """
    errors = error_lines(lines or [])
    if errors:
        return build_context(file_path=file_path, errors=errors)

    if lines is None or not load_finished(lines):
        return (
            f"Reloaded Hammerspoon after the edit to {file_path}, but the load never finished, "
            "so it is unconfirmed. Check the console before reporting the change."
        )

    return None
