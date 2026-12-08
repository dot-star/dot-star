"""
Capture and raise the session's terminal window for `announce_window_state.py`.

Import-only (no shebang, not executable): the `announce_window_state_*` modules
import it from the hooks directory, which Python puts on `sys.path` when it runs
a script there.
"""

from dataclasses import dataclass

from announce_window_state_models import Session
from announce_window_state_scripting import HAMMERSPOON_TIMEOUT_SECONDS
from announce_window_state_scripting import log
from announce_window_state_scripting import lua_quote
from announce_window_state_scripting import run_hammerspoon
from announce_window_state_scripting import run_osascript
from find_ghostty_window_by_tty import label_ghostty_tab_for_tty
from terminal_tty import IN_GHOSTTY
from terminal_tty import IN_TERMINAL_APP
from terminal_tty import controlling_tty

GHOSTTY_BUNDLE_ID = "com.mitchellh.ghostty"

# Wait for Ghostty to retitle the window, which takes a frame or two.
# Stay inside the Hammerspoon timeout, so a label that never shows fails here.
LABEL_WAIT_SECONDS = 0.5

# Re-read the window titles this often while the label is pending.
LABEL_POLL_SECONDS = 0.05


@dataclass(frozen=True)
class Window:
    """A terminal window captured at session launch, as Terminal.app or Hammerspoon identifies it."""

    id: str
    bundle_id: str

    def lua_args(self) -> str:
        """
        Returns the window as the leading Lua arguments `notify_claude_session_windows` functions take.

        :return: Window id, then the bundle id as a Lua string literal.
        """
        return f"{self.id}, {lua_quote(self.bundle_id)}"

    def raise_lua(self) -> str:
        """
        Returns Lua statements that focus the window, falling back to activating its app.

        :return: Lua source whose `return` reports what got raised.
        """
        return f"""
        return require("notify_claude_session_windows").raise({self.lua_args()})
        """


def capture_window_id(session: Session) -> None:
    """
    Record the session's window at launch.

    Terminal.app yields a bare window id. Hammerspoon yields the window id and
    the owning app's bundle id, space-separated, so the raise can fall back to
    activating the app when the window has slipped behind another tab.

    Under Ghostty the window is found by the session's tty, since the focused
    window can still be another session's while a new window opens. Other
    emulators record the focused window.

    :param session: Claude session the record is filed under.
    """
    if IN_TERMINAL_APP:
        result = run_osascript(
            'tell application "Terminal" to id of front window',
            "capture window id",
        )

        if result.returncode != 0:
            return

        record = result.stdout.strip()
    elif IN_GHOSTTY:
        record = ghostty_window_record(session=session)

        if not record:
            log(f"no Ghostty window found by tty at launch; cannot record one for session {session.id}")
            return
    else:
        record = run_hammerspoon(
            lua="""
            local window = hs.window.focusedWindow()
            if window == nil or window:id() == nil then
                return ""
            end
            return string.format("%d %s", window:id(), window:application():bundleID() or "")
            """,
            action="capture window id",
            session=session,
        )

        if not record:
            log(f"no focused window at launch; cannot record one for session {session.id}")
            return

    session.window_file.write_text(record)
    log(f"captured window {record} for session {session.id}")


def ghostty_window_record(session: Session) -> str | None:
    """
    Returns the Hammerspoon record of the Ghostty window holding the session's tty.

    Ghostty's AppleScript knows each terminal's tty but not the window id
    Hammerspoon uses, so this labels the session's tab with a name no other
    window carries, finds the window showing it, then clears the label.

    :param session: Claude session whose window to find.
    :return: The window id and bundle id, space-separated, or None when the
        tty, its tab or the labeled window can't be found.
    """
    tty = controlling_tty()

    if tty is None:
        log(f"no controlling tty for session {session.id}; cannot find its Ghostty window")
        return None

    label = f"claude-window-{session.id}"

    if not label_ghostty_tab_for_tty(tty=tty, label=label, log=log):
        return None

    try:
        record = run_hammerspoon(
            lua=find_labeled_window_lua(label=label),
            action="find labeled Ghostty window",
            session=session,
        )
    finally:
        label_ghostty_tab_for_tty(tty=tty, label="", log=log)

    return record or None


def find_labeled_window_lua(label: str) -> str:
    """
    Returns Lua that polls Ghostty's windows for one whose title shows the label.

    Matches a substring rather than the whole title, since Ghostty prefixes a
    title with a bell mark while the tab has rung.

    :param label: Tab label to look for (e.g. "claude-window-<session id>").
    :return: Lua source returning the window id and bundle id, space-separated,
        or "" when no window shows the label in time.
    """
    attempts = round(min(LABEL_WAIT_SECONDS, HAMMERSPOON_TIMEOUT_SECONDS / 2) / LABEL_POLL_SECONDS)
    poll_microseconds = round(LABEL_POLL_SECONDS * 1_000_000)

    return f"""
    local label = {lua_quote(label)}
    for attempt = 1, {attempts} do
        for _, app in ipairs(hs.application.applicationsForBundleID({lua_quote(GHOSTTY_BUNDLE_ID)})) do
            for _, window in ipairs(app:allWindows()) do
                if window:title():find(label, 1, true) ~= nil then
                    return string.format("%d %s", window:id(), app:bundleID())
                end
            end
        end
        hs.timer.usleep({poll_microseconds})
    end
    return ""
    """


def recorded_window(session: Session) -> Window | None:
    """
    Returns the window recorded for the session at launch.

    :param session: Claude session whose window record to read.
    :return: The window, with an empty bundle id under Terminal.app, or None
        when no record is on file or the record is empty.
    """
    path = session.window_file

    if not path.exists():
        return None

    fields = path.read_text().strip().split()

    if not fields:
        return None

    return Window(id=fields[0], bundle_id=fields[1] if len(fields) > 1 else "")


def focus_window(session: Session) -> None:
    """
    Force the recorded window to the frontmost layer.

    :param session: Claude session whose window record to raise.
    """
    if not session.window_file.exists():
        log(
            f"no window id on file for session {session.id}; cannot raise (SessionStart blocked, or removed mid-session; see session_window_record_removals.log)"
        )
        return

    window = recorded_window(session=session)

    if window is None:
        return

    window_id = window.id

    # Leave focus alone while a window of the session's own terminal app is
    # frontmost: the user may be mid-keystroke in another session, and a raise
    # would redirect their typing. The title, bell and notification still fire.
    if IN_TERMINAL_APP:
        result = run_osascript(
            'tell application "Terminal" to get frontmost',
            "check Terminal focus",
        )

        if result.returncode == 0 and result.stdout.strip() == "true":
            log(f"Terminal is frontmost (typing?); window {window_id} left alone")
            return

        run_osascript(
            f'tell application "Terminal" to set frontmost of window id {window_id} to true',
            f"raise window {window_id}",
        )
        return

    bundle_id = window.bundle_id
    outcome = run_hammerspoon(
        lua=f"""
        local focused = hs.window.focusedWindow()
        if focused ~= nil and focused:application():bundleID() == "{bundle_id}" then
            return "{bundle_id} is frontmost (typing?); window {window_id} left alone"
        end
        {window.raise_lua()}
        """,
        action=f"raise window {window_id}",
        session=session,
    )

    if outcome:
        log(outcome)
