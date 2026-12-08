"""
Find the Ghostty window and tab holding a given tty, through Ghostty's AppleScript.

Import-only (no shebang, not executable): `announce_window_state_windows.py` and
`open_status_on_commit_menu.py` import it from the hooks directory, which Python
puts on `sys.path` when it runs a script there.

The tty belongs to the session itself, so a match can't land on another
session's window the way reading whichever window has focus can when a new
window hasn't taken focus yet.
"""

import subprocess
from collections.abc import Callable

# Walk every terminal of every tab, since a split puts several terminals in one tab.
# Fill the slot with a statement run on the matching tab, or leave it empty.
FIND_TAB_SCRIPT_TEMPLATE = """
on run argv
    set wantedTty to item 1 of argv
    tell application "Ghostty"
        repeat with candidateWindow in windows
            repeat with candidateTab in tabs of candidateWindow
                repeat with candidateTerminal in terminals of candidateTab
                    if tty of candidateTerminal is wantedTty then
                        {on_match}
                        return id of candidateWindow
                    end if
                end repeat
            end repeat
        end repeat
    end tell
    return ""
end run
"""

# Read the label from argv rather than splicing it in, so nothing in it needs AppleScript escaping.
SET_LABEL_STATEMENT = "set name override of candidateTab to item 2 of argv"


def run_find_tab_script(
    tty: str,
    label: str | None,
    log: Callable[[str], None],
) -> str | None:
    """
    Runs `FIND_TAB_SCRIPT_TEMPLATE` for the tty, returning the id of the window holding it.

    :param tty: /dev path of the session's terminal (e.g. "/dev/ttys003").
    :param label: Name override to set on the tab holding the tty, "" to clear
        one or None to leave the tab's name alone.
    :param log: Caller's log, so a failure lands beside its other lines.
    :return: The Ghostty window id (e.g. "tab-group-123456789"), or None when
        no terminal holds the tty or osascript failed.
    """
    if label is None:
        script = FIND_TAB_SCRIPT_TEMPLATE.format(on_match="")
        args = [tty]
    else:
        script = FIND_TAB_SCRIPT_TEMPLATE.format(on_match=SET_LABEL_STATEMENT)
        args = [tty, label]

    result = subprocess.run(
        ["osascript", "-", *args],
        input=script,
        capture_output=True,
        text=True,
        check=False,
    )

    if result.returncode != 0:
        log(f"find Ghostty window for {tty} failed (osascript exit {result.returncode}): {result.stderr.strip()}")
        return None

    window_id = result.stdout.strip()

    if not window_id:
        log(f"no Ghostty terminal holds {tty}")
        return None

    return window_id


def ghostty_window_for_tty(
    tty: str,
    log: Callable[[str], None],
) -> str | None:
    """
    Returns the id of the Ghostty window holding the tty.

    :param tty: /dev path of the session's terminal (e.g. "/dev/ttys003").
    :param log: Caller's log, so a failure lands beside its other lines.
    :return: The Ghostty window id (e.g. "tab-group-123456789"), or None when
        no terminal holds the tty or osascript failed.
    """
    return run_find_tab_script(tty=tty, label=None, log=log)


def label_ghostty_tab_for_tty(
    tty: str,
    label: str,
    log: Callable[[str], None],
) -> bool:
    """
    Sets the name override of the Ghostty tab holding the tty.

    :param tty: /dev path of the session's terminal (e.g. "/dev/ttys003").
    :param label: Name to show on the tab, or "" to clear the override and
        show the terminal's own title again.
    :param log: Caller's log, so a failure lands beside its other lines.
    :return: True when a tab holding the tty was found and labeled.
    """
    return run_find_tab_script(tty=tty, label=label, log=log) is not None
