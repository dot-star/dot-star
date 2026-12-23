"""
Label the session's terminal tab for `announce_window_state.py`: the `[STATE] <Objective>` title and the bell.

Import-only (no shebang, not executable): the `announce_window_state_*` modules
import it from the hooks directory, which Python puts on `sys.path` when it runs
a script there.
"""

import json
import os

from announce_window_state_models import Session
from announce_window_state_scripting import log
from claude_session_dir import claude_session_dir
from terminal_tty import controlling_tty
from terminal_tty import write_to_terminal

WINDOW_OBJECTIVE = os.environ.get("CLAUDE_OBJECTIVE", "Claude Code")

# Flag a pane that wears no session color from this one. Keep it in step with
# `background` in tools/ghostty/config.
CONFIGURED_BACKGROUND = "#000000"

# Send the flag only where the shader reads it; any other emulator would paint
# the pane's background instead.
IN_GHOSTTY = os.environ.get("TERM_PROGRAM") == "ghostty"


def write_to_own_tab(payload: str) -> None:
    """
    Send raw bytes straight to the session's tab, bypassing the hook pipe.

    :param payload: Escape sequence or bell to emit, terminator included.
    """
    dev = controlling_tty()

    if dev is None:
        log(f"no controlling tty for ppid {os.getppid()}; title/bell skipped")
        return

    error = write_to_terminal(dev, payload)

    if error is not None:
        log(f"write to {dev} failed: {error}")


def session_background(session: Session) -> str | None:
    """
    Returns the background `color_tab_per_session.py` gave the session's pane.

    :param session: Claude session whose color record to read.
    :return: Color as "#rrggbb", or None when the pane wears the configured background.
    """
    try:
        record = json.loads(session.color_file.read_text())
    except (OSError, ValueError):
        return None

    return record.get("background")


def attention_background(background: str) -> str:
    """
    Returns a background with its red channel made odd, which the Ghostty shader rings red.

    One step is too small to see, so the pane keeps its color while flagged.
    Keep it in step with `needsAttention` in tools/ghostty/shaders/ring_split_edges.glsl.

    :param background: Color to flag, as "#rrggbb".
    :return: The flagged color, as "#rrggbb".
    """
    red = int(background[1:3], 16) | 1

    return f"#{red:02x}{background[3:]}"


def flag_attention(
    session: Session,
    needs_attention: bool,
) -> None:
    """
    Set or clear the background flag that rings the session's Ghostty pane red.

    :param session: Claude session whose pane to flag.
    :param needs_attention: True while a prompt waits on the user's answer.
    """
    if not IN_GHOSTTY:
        return

    background = session_background(session=session)

    if needs_attention:
        flagged = attention_background(background=background or CONFIGURED_BACKGROUND)
        write_to_own_tab(f"\033]11;{flagged}\007")
    elif background is None:
        reset_background()
    else:
        write_to_own_tab(f"\033]11;{background}\007")


def reset_background() -> None:
    """Put the session's Ghostty pane back to the configured background (OSC 111)."""
    if not IN_GHOSTTY:
        return

    write_to_own_tab("\033]111\007")


def objective(session: Session) -> str:
    """
    Returns the objective to label this session's window with.

    Prefers the session's caveman summary marker, which the statusline renders
    too, so the title and the bar name the work the same way. Falls back to the
    window-scoped `WINDOW_OBJECTIVE` before the marker exists (SessionStart, the
    first prompt) or when the session id is missing.

    :param session: Claude session whose marker to read.
    :return: First line of the objective marker, else `WINDOW_OBJECTIVE`.
    """
    session_dir = claude_session_dir(session.id)

    if session_dir is None:
        return WINDOW_OBJECTIVE

    try:
        first_line = (session_dir / "objective").read_text().partition("\n")[0].strip()
    except OSError:
        return WINDOW_OBJECTIVE

    return first_line or WINDOW_OBJECTIVE


def set_title(
    state: str,
    session: Session,
) -> None:
    """
    Set the tab/window title to `[STATE] <Objective>` via an OSC escape.

    :param state: Label for the bracket (e.g. "RUNNING", "READY").
    :param session: Claude session whose objective fills the title.
    """
    write_to_own_tab(f"\033]0;[{state}] {objective(session=session)}\007")
