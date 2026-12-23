#!/usr/bin/env python3
"""
Color the terminal tab per Claude Code session so sessions stay tellable apart.

Wired in settings.json so each event runs this script with the event name as
argv[1] and the event's JSON payload on stdin:

  SessionStart -> derive the session's color, save the tab's look, apply the color.
  SessionEnd   -> put the saved look back.

The color starts from a hash of the session id, then moves to the hue farthest
from every other running session's, so they stay easy to tell apart. It holds
still for a whole session. `CLAUDE_SESSION_COLOR` picks the mechanisms,
comma-separated:

  tint    -> repaint the tab's background with a dark wash of the session's hue
  profile -> switch the tab to one of `PROFILES`, picked by the same hash
  stripe  -> write the color file only; `render_statusline.sh` paints the status bar

Set it to "off" for no color at all; unset behaves like `DEFAULT_MODES`. With
both "profile" and "tint" on, the profile lands first and the tint overrides its
background.

Pick the paint mechanism by the emulator claude runs in, read off TERM_PROGRAM:

  Terminal.app -> drive the tab through Terminal's AppleScript dictionary. Under
                  any other emulator that `tell application "Terminal"` would
                  launch Terminal.app just to answer, popping up an empty window.
  anything else -> write OSC 11 (set background) and OSC 111 (reset it) straight
                  to the session's tty, which Ghostty and most modern emulators
                  honor. Only "tint" ports; "profile" has no equivalent outside
                  Terminal.app and is skipped there.

The derived color and the saved look go to /tmp/claude/<short-session-id>/color.json,
which `render_statusline.sh` reads for the stripe. The hue and pane background
also go to the session's `.color` record in `STATE_DIR` while it runs, which
later sessions steer clear of and `announce_window_state_title.py` repaints from.

A crash skips SessionEnd and strands the color on the tab. Reset a stray
Terminal.app tab by picking any profile from Terminal > Settings, or run:

  osascript -e 'tell application "Terminal" to set current settings of selected tab of front window to settings set "Basic"'

Reset a stray tab in any other emulator from its own shell:

  printf '\\e]111\\a'

A missing macOS permission must never break Claude, so every skipped step and
osascript failure fails soft and is recorded to a log instead. Tail it while
debugging "nothing happened":

  tail -f ~/.cache/claude-state-hook/session_color.log
"""

import colorsys
import fcntl
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any

from announce_window_state_models import Session
from claude_session_dir import claude_session_dir
from terminal_tty import IN_TERMINAL_APP
from terminal_tty import STATE_DIR
from terminal_tty import append_log
from terminal_tty import controlling_tty
from terminal_tty import write_to_terminal

LOG_FILE = STATE_DIR / "session_color.log"

# Hold this lock while picking a hue, so sessions starting together see each other's.
LOCK_FILE = STATE_DIR / "session_color.lock"

MODES = ("profile", "stripe", "tint")

# Leave the pane background to the terminal, which marks the focused split by
# its own color; a tint would override it in every Claude pane.
DEFAULT_MODES = "stripe"

# Try this many evenly spaced hues when looking for the one farthest from every
# running session's.
HUE_CANDIDATES = 24

# Wash the tab background at this saturation and value: dark enough to keep
# light text readable, saturated enough to read as a color rather than as gray.
TINT_SATURATION = 0.55
TINT_VALUE = 0.15

# Paint the status bar brighter than the tab, since it covers one row rather
# than the whole window.
STRIPE_SATURATION = 0.60
STRIPE_VALUE = 0.32

# Rotate through the dark stock Terminal profiles in "profile" mode. Leave the
# light ones out; they'd flip the whole window's contrast mid-session.
PROFILES = (
    "Clear Dark",
    "Grass",
    "Homebrew",
    "Ocean",
    "Pro",
    "Red Sands",
)

# Reach the session's own tab by the tty it owns rather than by the frontmost
# window, so a session started in a background window still colors itself.
TAB_SCRIPT = """
tell application "Terminal"
    repeat with candidate_window in windows
        repeat with candidate_tab in tabs of candidate_window
            if tty of candidate_tab is "{tty}" then
                {body}
            end if
        end repeat
    end repeat
end tell
"""


def log(message: str) -> None:
    """Append a timestamped diagnostic line so soft failures stay visible."""
    append_log(LOG_FILE, message)


def run_osascript(
    script: str,
    action: str,
) -> subprocess.CompletedProcess[str]:
    """Run an AppleScript snippet, logging any failure with a permission hint."""
    result = subprocess.run(
        ["osascript", "-e", script],
        capture_output=True,
        text=True,
        check=False,
    )

    if result.returncode != 0:
        stderr = result.stderr.strip()
        log(f"{action} failed (osascript exit {result.returncode}): {stderr}")

        # -1743 is macOS's "not authorized to send Apple events": Automation is off.
        if "-1743" in stderr or "Not authorized" in stderr:
            log("  fix: System Settings > Privacy & Security > Automation > Terminal > enable Terminal")

    return result


def tell_tab(
    tty: str,
    body: str,
    action: str,
) -> subprocess.CompletedProcess[str]:
    """Run an AppleScript body against the Terminal tab that owns `tty`."""
    return run_osascript(TAB_SCRIPT.format(tty=tty, body=body), action)


def read_tab(
    tty: str,
    expression: str,
) -> str | None:
    """Return an AppleScript property of the session's tab, or None if unreadable."""
    result = tell_tab(tty, f"return {expression}", f"read {expression}")

    if result.returncode != 0:
        return None

    return result.stdout.strip() or None


def state_file(session_id: str) -> Path | None:
    """Return the session-scoped path holding the derived color and saved look."""
    session_dir = claude_session_dir(session_id)

    if session_dir is None:
        return None

    return session_dir / "color.json"


def read_state(path: Path) -> dict[str, Any]:
    """Return the state an earlier SessionStart wrote, or an empty one when there is none."""
    try:
        state = json.loads(path.read_text())
    except (OSError, ValueError):
        return {}

    if not isinstance(state, dict):
        return {}

    return state


def selected_modes() -> set[str]:
    """Return the mechanisms named by CLAUDE_SESSION_COLOR, as a set."""
    raw = os.environ.get("CLAUDE_SESSION_COLOR", DEFAULT_MODES)
    modes = set()

    for raw_name in raw.split(","):
        name = raw_name.strip().lower()
        if name in MODES:
            modes.add(name)
        elif name and name != "off":
            log(f"ignoring unknown CLAUDE_SESSION_COLOR mode {name!r}")

    return modes


def hsv_to_rgb(
    hue: float,
    saturation: float,
    value: float,
    depth: int,
) -> list[int]:
    """Convert an HSV color to an integer RGB triple scaled to `depth` (e.g. 255)."""
    channels = colorsys.hsv_to_rgb(hue / 360.0, saturation, value)

    return [round(channel * depth) for channel in channels]


def tint_background(hue: float) -> str:
    """
    Returns the pane background for a hue, with an even red channel.

    An odd red channel is the flag `announce_window_state_title.py` sets to ring
    the pane red.

    :param hue: Position on the color wheel, in degrees.
    :return: Color as "#rrggbb".
    """
    red, green, blue = hsv_to_rgb(hue=hue, saturation=TINT_SATURATION, value=TINT_VALUE, depth=255)
    even_red = red - red % 2

    return f"#{even_red:02x}{green:02x}{blue:02x}"


def hue_distance(
    first: float,
    second: float,
) -> float:
    """
    Returns the degrees between two hues, the short way around the color wheel.

    :param first: One hue, in degrees.
    :param second: The other hue, in degrees.
    """
    distance = abs(first - second) % 360

    return min(distance, 360 - distance)


def pick_hue(
    preferred: float,
    taken: list[float],
) -> float:
    """
    Returns the hue farthest from every taken one.

    :param preferred: Hue to use when nothing is taken, and to start the search from.
    :param taken: Hues the other running sessions wear.
    :return: The picked hue, in degrees.
    """
    if not taken:
        return preferred

    best_hue = preferred
    best_gap = -1.0
    for candidate in range(HUE_CANDIDATES):
        hue = (preferred + candidate * 360 / HUE_CANDIDATES) % 360
        gap = 360.0
        for taken_hue in taken:
            gap = min(gap, hue_distance(first=hue, second=taken_hue))

        if gap > best_gap:
            best_hue = hue
            best_gap = gap

    return best_hue


def running_hues(session: Session) -> list[float]:
    """
    Returns the hues of the other running sessions.

    :param session: Claude session to leave out.
    """
    hues: list[float] = []
    for path in STATE_DIR.glob("*.color"):
        hue = read_state(path=path).get("hue")
        if path == session.color_file:
            continue
        elif hue is None:
            continue

        hues.append(hue)

    return hues


def claim_hue(
    session: Session,
    preferred: float,
    tinted: bool,
) -> float:
    """
    Pick the session's hue and record it, so later sessions steer clear of it.

    Keeps the recorded hue when there is one: a later SessionStart (a
    compaction) fires mid-session.

    :param session: Claude session to color.
    :param preferred: Hue to use when no other session is running.
    :param tinted: True when the pane background wears the hue too.
    :return: The session's hue, in degrees.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)

    with open(LOCK_FILE, "w") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        hue = read_state(path=session.color_file).get("hue")

        if hue is None:
            taken = running_hues(session=session)
            hue = round(pick_hue(preferred=preferred, taken=taken), 1)

        record: dict[str, Any] = {"hue": hue}
        if tinted:
            record["background"] = tint_background(hue=hue)

        # Write through a rename, so a reader never sees half a record.
        temporary = session.color_file.with_name(f"{session.color_file.name}.tmp")
        temporary.write_text(json.dumps(record, sort_keys=True))
        temporary.replace(session.color_file)

    return hue


def apply_profile(
    tty: str,
    profile: str,
) -> None:
    """Switch the session's tab to a named Terminal profile."""
    tell_tab(
        tty,
        f'set current settings of candidate_tab to settings set "{profile}"',
        f"set profile {profile}",
    )


def apply_background(
    tty: str,
    rgb: list[int] | list[str],
) -> None:
    """Repaint the session's tab background with a 16-bit-per-channel RGB triple."""
    tell_tab(
        tty,
        "set background color of candidate_tab to {{{}}}".format(", ".join(str(channel) for channel in rgb)),
        f"set background {rgb}",
    )


def write_osc(
    tty: str,
    payload: str,
    action: str,
) -> None:
    """
    Write an escape sequence straight to the session's tty, logging any failure.

    :param tty: /dev path of the tab to paint (e.g. "/dev/ttys003").
    :param payload: Escape sequence to emit, terminator included.
    :param action: Short label for the log line (e.g. "set background").
    """
    error = write_to_terminal(tty, payload)

    if error is not None:
        log(f"{action} failed (write to {tty}): {error}")


def apply_background_osc(
    tty: str,
    color: str,
) -> None:
    """
    Repaint the session's pane background through OSC 11.

    :param tty: /dev path of the tab to paint (e.g. "/dev/ttys003").
    :param color: Color as "#rrggbb".
    """
    write_osc(tty, f"\033]11;{color}\a", f"set background {color}")


def reset_background_osc(tty: str) -> None:
    """
    Put the pane background back to the emulator's configured color through OSC 111.

    :param tty: /dev path of the tab to reset (e.g. "/dev/ttys003").
    """
    write_osc(tty, "\033]111\a", "reset background")


def on_session_start(event: dict[str, Any]) -> None:
    """
    Derive this session's color, save the tab's current look, and apply it.

    :param event: SessionStart hook payload, parsed JSON of any shape (e.g. {"session_id": "..."}).
    """
    modes = selected_modes()

    if not modes:
        return

    session_id = event.get("session_id", "")
    path = state_file(session_id)

    if path is None:
        log("no session id on the payload; skipping")
        return

    # Spread sessions around the color wheel: the first digest byte picks the
    # preferred hue, the second picks the profile.
    digest = hashlib.sha256(session_id.encode()).digest()
    hue = claim_hue(
        session=Session(id=session_id),
        preferred=digest[0] / 255.0 * 360.0,
        tinted="tint" in modes,
    )

    state = {"hue": hue, "modes": sorted(modes)}

    if "stripe" in modes:
        state["stripe"] = ";".join(str(channel) for channel in hsv_to_rgb(hue, STRIPE_SATURATION, STRIPE_VALUE, 255))

    if "profile" in modes or "tint" in modes:
        tty = controlling_tty()
        if tty is None:
            log(f"no controlling tty for ppid {os.getppid()}; tab left alone")
        elif IN_TERMINAL_APP:
            state["tty"] = tty
            previous = read_state(path)

            # Keep the look the session's first SessionStart saved: a later one
            # (a compaction) finds the tab already wearing the session's color.
            if previous.get("tty") == tty and "saved_profile" in previous:
                state["saved_profile"] = previous["saved_profile"]
                state["saved_background"] = previous.get("saved_background")
            else:
                state["saved_profile"] = read_tab(tty, "name of current settings of candidate_tab")
                state["saved_background"] = read_tab(tty, "background color of candidate_tab")

            # Land the profile first: it carries its own background, which the
            # tint below is meant to override when both modes are on.
            if "profile" in modes:
                apply_profile(tty, PROFILES[digest[1] % len(PROFILES)])

            if "tint" in modes:
                apply_background(tty, hsv_to_rgb(hue, TINT_SATURATION, TINT_VALUE, 65535))
        else:
            state["tty"] = tty

            if "profile" in modes:
                log("not in Terminal.app (TERM_PROGRAM={!r}); profile skipped".format(os.environ.get("TERM_PROGRAM")))

            if "tint" in modes:
                apply_background_osc(tty=tty, color=tint_background(hue=hue))

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(state, indent=2, sort_keys=True))
    log(f"SessionStart: {state}")


def on_session_end(event: dict[str, Any]) -> None:
    """
    Put back the tab's look saved at SessionStart.

    :param event: SessionEnd hook payload, parsed JSON of any shape (e.g. {"reason": "exit"}).
    """
    session_id = event.get("session_id", "")
    path = state_file(session_id=session_id)

    if path is None:
        return

    # Free the hue for later sessions.
    Session(id=session_id).color_file.unlink(missing_ok=True)

    if not path.exists():
        return

    state = json.loads(path.read_text())
    tty = state.get("tty")

    if tty is None:
        return

    if IN_TERMINAL_APP:
        # Restore in the same order the colors were applied, so a saved background
        # overrides whatever background the saved profile carries.
        if state.get("saved_profile"):
            apply_profile(tty, state["saved_profile"])

        if state.get("saved_background"):
            apply_background(tty, state["saved_background"].split(", "))
    elif "tint" in state.get("modes", []):
        reset_background_osc(tty)

    log("SessionEnd ({}): restored {}".format(event.get("reason", "?"), tty))


def main() -> None:
    event_name = sys.argv[1] if len(sys.argv) > 1 else ""

    try:
        event: dict[str, Any] = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        event = {}

    if event_name == "SessionStart":
        on_session_start(event)
    elif event_name == "SessionEnd":
        on_session_end(event)


if __name__ == "__main__":
    main()
