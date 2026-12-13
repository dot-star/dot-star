"""
Shared plumbing for hooks that write escape sequences to the session's terminal.

Import-only (no shebang, not executable): the `announce_window_state_*` modules,
`color_tab_per_session.py`, `open_status_on_commit_menu.py` and
`report_cwd_for_new_tabs.py` import it from the hooks directory, which Python
puts on `sys.path` when it runs a script there.

Hooks run with piped stdio, so `/dev/tty` is closed to them; the terminal is
reached through the tty the parent claude process owns, and every write fails
soft so a missing permission never breaks Claude.
"""

import os
import subprocess
from datetime import datetime
from pathlib import Path

# Read the folder the hooks write session records and logs to from the one file
# the shell include and the Hammerspoon module read too, so the three sides
# can't drift apart.
STATE_DIR_FILE = Path(__file__).resolve().parent / "claude_state_dir.txt"
STATE_DIR = Path(STATE_DIR_FILE.read_text().strip()).expanduser()

# Gate emulator-specific paths on the emulator claude runs in. Hooks inherit
# claude's environment, and Terminal.app stamps this value on every shell it
# opens.
IN_TERMINAL_APP = os.environ.get("TERM_PROGRAM") == "Apple_Terminal"
IN_GHOSTTY = os.environ.get("TERM_PROGRAM") == "ghostty"


def append_log(
    log_file: Path,
    message: str,
) -> None:
    """
    Append a timestamped diagnostic line so soft failures stay visible.

    :param log_file: Path of the hook's own log under `STATE_DIR`.
    :param message: Line to record, without a timestamp or newline.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().astimezone().strftime("%Y-%m-%d %H:%M:%S")

    with open(log_file, "a") as handle:
        handle.write(f"{stamp} {message}\n")


def controlling_tty() -> str | None:
    """Return the /dev path of the terminal tab that owns the claude process, or None."""
    process_id = claude_process_id()

    if process_id is None:
        return None

    # Read the tty off claude itself, unaffected by the hook's piped stdio. ps
    # reports it abbreviated (e.g. "s003"), so re-expand to a /dev path.
    result = subprocess.run(
        ["ps", "-o", "tty=", "-p", str(process_id)],
        capture_output=True,
        text=True,
        check=False,
    )
    name = result.stdout.strip()

    if result.returncode != 0:
        return None
    elif not name:
        return None
    elif name.startswith("?"):
        return None

    if not name.startswith("tty"):
        name = "tty" + name

    return "/dev/" + name


def claude_process_id() -> int | None:
    """
    Returns the id of the claude process the hook runs under.

    Walks up from the hook's parent rather than trusting it, since claude runs
    some hook events under a launcher that has no terminal of its own.

    :return: The claude process id, or None when no ancestor is claude.
    """
    process_id = os.getppid()

    while process_id > 1:
        result = subprocess.run(
            ["ps", "-o", "ppid=,comm=", "-p", str(process_id)],
            capture_output=True,
            text=True,
            check=False,
        )

        if result.returncode != 0:
            return None

        parent_id, command = result.stdout.strip().split(maxsplit=1)

        if Path(command).name == "claude":
            return process_id

        process_id = int(parent_id)

    return None


def write_to_terminal(
    tty: str,
    payload: str,
) -> OSError | None:
    """
    Write raw bytes straight to the session's tty.

    :param tty: /dev path of the tab to write to (e.g. "/dev/ttys003").
    :param payload: Escape sequence to emit, terminator included.
    :return: The `OSError` when the write failed, so the caller can log it
        under its own action label; None on success.
    """
    try:
        with open(tty, "w") as terminal:
            terminal.write(payload)
    except OSError as error:
        return error

    return None
