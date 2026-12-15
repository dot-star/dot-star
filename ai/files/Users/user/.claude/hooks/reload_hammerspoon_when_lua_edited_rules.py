"""
Decide when a Lua edit needs a Hammerspoon reload and which console lines report a failed load.

Import-only (no shebang, not executable): `reload_hammerspoon_when_lua_edited.py`
is the hook that runs the reload and reads the console.

Hammerspoon loads the live dot-star tree, so only an edit there changes what it
runs; an edit in a worktree copy reaches it only once landed. The console keeps
every line across reloads, so the hook writes a unique marker into it before
reloading and reads only the lines after that marker.

A reply's edits reload Hammerspoon once, when the reply ends: each edit records
its file in the session's hold file, which `reload_on_config_change.lua` reads
as a reason to skip its own reload, so a half-finished edit never loads.
"""

import os
import re
from pathlib import Path

# Name the hold file in each session dir; `reload_on_config_change.lua` looks for this same name.
HOLD_FILE_NAME = "hammerspoon_reload_hold"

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


def add_to_hold(
    hold_path: Path,
    file_path: str,
) -> None:
    """
    Records an edited file in a session's hold, creating the hold on the reply's first edit.

    Rewrites the hold on every edit, even one to a file already listed, so its
    modified time tracks the latest edit; the Lua watcher stops honoring a hold
    once that time goes stale.

    :param hold_path: The session's hold file (e.g. `/tmp/claude/1234567/hammerspoon_reload_hold`).
    :param file_path: Lua file the edit lands in.
    """
    held: list[str] = []
    if hold_path.exists():
        held = hold_path.read_text().splitlines()

    if file_path not in held:
        held.append(file_path)

    hold_path.parent.mkdir(parents=True, exist_ok=True)
    hold_path.write_text("".join(f"{path}\n" for path in held))


def take_hold(hold_path: Path) -> list[str] | None:
    """
    Releases a session's hold and returns the files it recorded.

    :param hold_path: The session's hold file (e.g. `/tmp/claude/1234567/hammerspoon_reload_hold`).
    :return: Files edited while the hold stood, or None when the session held nothing.
    """
    if not hold_path.exists():
        return None

    held = hold_path.read_text().splitlines()
    hold_path.unlink()
    return held


def console_lines_after(
    console: str,
    marker: str,
) -> list[str]:
    """
    Returns the console lines printed after the last line carrying a marker.

    A timestamp can't split two reloads in one second, so the hook writes a
    marker unique to this reload and only what follows it counts.

    :param console: Console text, oldest line first.
    :param marker: Text the hook wrote into the console just before reloading.
    :return: Lines after the marker; empty while the marker isn't in the text read.
    """
    lines = console.splitlines()
    for index in range(len(lines) - 1, -1, -1):
        if marker in lines[index]:
            return lines[index + 1 :]

    return []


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
    file_paths: list[str],
    errors: list[str],
) -> str:
    """
    Builds the report for a reload whose console shows errors.

    :param file_paths: Lua files this reply edited (e.g. `["/a/dots.lua"]`).
    :param errors: Console lines carrying an error marker.
    :return: Context text for Claude.
    """
    lines = [
        f"Hammerspoon reloaded after this reply's edits to {', '.join(file_paths)}, and its console reports errors:"
    ]
    lines.extend(errors)
    lines.append("Fix the error before reporting the change; the module may not have loaded.")
    return "\n".join(lines)


def reload_report(
    file_paths: list[str],
    lines: list[str] | None,
) -> str | None:
    """
    Decides what to tell Claude about a reload from the console lines it printed.

    Errors win over everything else, since a failed init.lua never prints its
    finish line. A load that never finished is unconfirmed rather than clean, so
    a hang or a slow load never passes as success.

    :param file_paths: Lua files this reply edited (e.g. `["/a/dots.lua"]`).
    :param lines: Console lines since the reload, or None when the console never answered.
    :return: Context text for Claude, or None when the load finished cleanly.
    """
    errors = error_lines(lines or [])
    if errors:
        return build_context(file_paths=file_paths, errors=errors)

    if lines is None or not load_finished(lines):
        return (
            f"Reloaded Hammerspoon after this reply's edits to {', '.join(file_paths)}, but the load never finished, "
            "so it is unconfirmed. Check the console before reporting the change."
        )

    return None
