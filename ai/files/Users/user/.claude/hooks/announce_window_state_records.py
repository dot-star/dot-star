"""
Record each session's state word (busy, decision or ready) for `announce_window_state.py`, which Hammerspoon's page dots read.

The word is derived, never set directly: "decision" while any prompt is open,
else the turn's own word. Each open prompt is one file under the session's
waiting folder, named for the agent that raised it, because subagents (e.g. an
`Agent` fork) share their parent's session id. A record per agent keeps one
agent's finished tool from ending another agent's prompt.

Import-only (no shebang, not executable): the `announce_window_state_*` modules
import it from the hooks directory, which Python puts on `sys.path` when it runs
a script there.
"""

import fcntl
import hashlib
import shutil
import time
from collections.abc import Generator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from announce_window_state_models import Session
from announce_window_state_notifications import withdraw_notification
from announce_window_state_scripting import log
from announce_window_state_title import flag_attention
from announce_window_state_title import reset_background
from terminal_tty import STATE_DIR

# Map each notification type to the session state it signals; leave the rest (e.g. "auth_success") unmapped.
NOTIFICATION_STATES = {
    "elicitation_dialog": "decision",
    "elicitation_url_dialog": "decision",
    "idle_prompt": "ready",
    "permission_prompt": "decision",
}

# Name the main thread's prompts, whose events carry no `agent_id`.
MAIN_AGENT = "main"

# Name a prompt raised by a notification, which carries no tool to key it by.
NOTIFICATION_PROMPT = "notification"


def agent_of(event: dict[str, Any]) -> str:
    """
    Returns the agent that fired the event.

    :param event: Hook payload; a subagent's carries `agent_id`, the main thread's doesn't.
    :return: The subagent's id, or `MAIN_AGENT`.
    """
    return event.get("agent_id") or MAIN_AGENT


def prompt_file(
    session: Session,
    agent: str,
    prompt: str,
) -> Path:
    """
    Returns the file marking one open prompt.

    :param session: Claude session the prompt is filed under.
    :param agent: Agent that raised the prompt (e.g. `MAIN_AGENT`).
    :param prompt: Tool the prompt asks about (e.g. "Bash"), or `NOTIFICATION_PROMPT`.
    :return: Path in the session's waiting folder.
    """
    return session.waiting_dir / f"{agent}.{prompt}"


def open_prompts(session: Session) -> list[Path]:
    """
    Returns the files of the session's open prompts.

    :param session: Claude session whose prompts to list.
    :return: One path per open prompt; empty when nothing waits on the user.
    """
    if not session.waiting_dir.is_dir():
        return []

    return list(session.waiting_dir.iterdir())


def open_prompt(
    session: Session,
    agent: str,
    prompt: str,
) -> None:
    """
    Marks a prompt as waiting on the user.

    :param session: Claude session the prompt is filed under.
    :param agent: Agent that raised the prompt (e.g. `MAIN_AGENT`).
    :param prompt: Tool the prompt asks about (e.g. "Bash"), or `NOTIFICATION_PROMPT`.
    """
    session.waiting_dir.mkdir(parents=True, exist_ok=True)
    prompt_file(session=session, agent=agent, prompt=prompt).touch()


def close_prompt(
    session: Session,
    agent: str,
    prompt: str,
) -> None:
    """
    Marks a prompt as answered.

    :param session: Claude session the prompt is filed under.
    :param agent: Agent that raised the prompt (e.g. `MAIN_AGENT`).
    :param prompt: Tool the prompt asks about (e.g. "Bash"), or `NOTIFICATION_PROMPT`.
    """
    prompt_file(session=session, agent=agent, prompt=prompt).unlink(missing_ok=True)


def claim_prompt_chimes(
    session: Session,
    event: dict[str, Any],
    claim: str,
) -> None:
    """
    Files the event's prompt as open with its chimes claimed, so its later notification stays quiet.

    Files the prompt rather than counting on `record_waiting_tool`, which a
    parallel hook runs and may not have reached yet. A newer request for the
    same tool takes the claim over, so one prompt never chimes for two requests.

    :param session: Claude session the prompt is filed under.
    :param event: PermissionRequest payload naming the tool.
    :param claim: Id unique to this request.
    """
    agent = agent_of(event=event)
    prompt = event.get("tool_name") or "-"

    with session_lock(session=session):
        open_prompt(session=session, agent=agent, prompt=prompt)
        prompt_file(session=session, agent=agent, prompt=prompt).write_text(claim)
        refresh_session_state(session=session)


def holds_prompt_chimes(
    session: Session,
    event: dict[str, Any],
    claim: str,
) -> bool:
    """
    Returns whether the request's prompt still waits on the user.

    :param session: Claude session the prompt is filed under.
    :param event: PermissionRequest payload naming the tool.
    :param claim: Id the request passed to `claim_prompt_chimes`.
    :return: False once the prompt was answered or a newer request took it over.
    """
    path = prompt_file(session=session, agent=agent_of(event=event), prompt=event.get("tool_name") or "-")

    try:
        return path.read_text() == claim
    except OSError:
        return False


def has_claimed_prompt(session: Session) -> bool:
    """
    Returns whether a request hook is already chiming for one of the session's open prompts.

    :param session: Claude session whose prompts to check.
    :return: True when a notification's chime would repeat the request's.
    """
    with session_lock(session=session):
        for path in open_prompts(session=session):
            if path.read_text():
                return True

    return False


def close_agent_prompts(
    session: Session,
    agent: str,
) -> None:
    """
    Marks every prompt one agent raised as answered.

    :param session: Claude session the prompts are filed under.
    :param agent: Agent whose prompts to close (e.g. `MAIN_AGENT`).
    """
    for path in open_prompts(session=session):
        if path.name.startswith(f"{agent}."):
            path.unlink(missing_ok=True)


def record_session_state(
    session: Session,
    state: str,
) -> None:
    """
    Record the session's state word for Hammerspoon's page dots to read, and flag the pane while it waits on a decision.

    Writes through a temp file and a rename, so the folder watcher never reads
    a half-written word. Skips the write when the file already holds the word,
    since every write sets off a full page-dots refresh in Hammerspoon.

    :param session: Claude session the state is filed under.
    :param state: One of "busy", "decision" or "ready".
    """
    if not session.id:
        return

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    path = session.state_file

    try:
        recorded = path.read_text()
    except OSError:
        recorded = None

    if recorded == state:
        return

    temporary = path.with_name(f"{path.name}.tmp")
    temporary.write_text(state)
    temporary.replace(path)

    # Repaint only when a prompt opens or closes, so a session's first state
    # can't overwrite the color a parallel SessionStart hook paints.
    if state == "decision":
        flag_attention(session=session, needs_attention=True)
    elif recorded == "decision":
        flag_attention(session=session, needs_attention=False)

    if state != "decision":
        withdraw_notification(session=session)


def refresh_session_state(session: Session) -> None:
    """
    Record "decision" while any prompt is open, else the turn's word.

    A session that never recorded a turn counts as busy, since an event fired.

    :param session: Claude session whose state to derive.
    """
    if open_prompts(session=session):
        record_session_state(session=session, state="decision")
        return

    try:
        turn = session.turn_file.read_text()
    except OSError:
        turn = "busy"

    record_session_state(session=session, state=turn)


def record_turn(
    session: Session,
    turn: str,
) -> None:
    """
    Record the turn's word ("busy" or "ready"), which shows whenever no prompt is open.

    :param session: Claude session the turn is filed under.
    :param turn: "busy" while Claude works, "ready" once the turn ends.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    session.turn_file.write_text(turn)


def record_fork_parent(
    session: Session,
    parent_id: str,
) -> None:
    """
    Record the session a fork came from, so Hammerspoon's page dots can bracket the fork's dot to its parent's.

    Writes through a temp file and a rename, the same as the state word, so the
    folder watcher never reads a half-written id.

    :param session: Forked Claude session the parent is filed under.
    :param parent_id: Session id the fork came from (e.g. `CLAUDE_FORKED_FROM`); empty for a session that wasn't forked.
    """
    if not session.id or not parent_id:
        return

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    path = session.parent_file
    temporary = path.with_name(f"{path.name}.tmp")
    temporary.write_text(parent_id)
    temporary.replace(path)


@contextmanager
def session_lock(session: Session) -> Generator[None]:
    """
    Hold the session's lock, so hooks running in parallel (sibling Stop hooks, several agents' tool events) can't interleave their state writes.

    :param session: Claude session whose lock to hold.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)

    with open(session.lock_file, "w") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def record_session_started(session: Session) -> None:
    """
    Mark a new or resumed session ready, dropping any prompt its last run left open.

    :param session: Claude session that started.
    """
    if not session.id:
        return

    with session_lock(session=session):
        shutil.rmtree(session.waiting_dir, ignore_errors=True)
        record_turn(session=session, turn="ready")
        refresh_session_state(session=session)


def record_waiting_tool(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Mark the event's agent as waiting on the user to answer a prompt for the event's tool.

    Keyed by tool name, since `PermissionRequest` carries no `tool_use_id`.

    :param session: Claude session the record is filed under.
    :param event: PermissionRequest or PreToolUse payload naming the tool.
    """
    if not session.id:
        return

    with session_lock(session=session):
        open_prompt(session=session, agent=agent_of(event=event), prompt=event.get("tool_name") or "-")
        refresh_session_state(session=session)


def record_tool_finished(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Close the agent's prompt for the finished tool and mark the session busy.

    A sibling tool or another agent's tool finishing leaves the prompt open, so
    only the waiting agent's own call ends it. The tool name stands in for the
    call, since its input can change once answered (e.g. `AskUserQuestion`).

    :param session: Claude session the record is filed under.
    :param event: PostToolUse or PostToolUseFailure payload naming the tool.
    """
    if not session.id:
        return

    agent = agent_of(event=event)

    with session_lock(session=session):
        close_prompt(session=session, agent=agent, prompt=event.get("tool_name") or "-")
        close_prompt(session=session, agent=agent, prompt=NOTIFICATION_PROMPT)
        record_turn(session=session, turn="busy")
        refresh_session_state(session=session)


def record_prompt_denied(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Close the agent's prompt for a tool call the user (or a rule) denied, which never reaches PostToolUse.

    :param session: Claude session the record is filed under.
    :param event: PermissionDenied payload naming the tool.
    """
    if not session.id:
        return

    agent = agent_of(event=event)

    with session_lock(session=session):
        close_prompt(session=session, agent=agent, prompt=event.get("tool_name") or "-")
        close_prompt(session=session, agent=agent, prompt=NOTIFICATION_PROMPT)
        refresh_session_state(session=session)


def record_agent_stopped(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Close every prompt a finished subagent left open.

    :param session: Claude session the subagent ran in.
    :param event: SubagentStop payload naming the agent.
    """
    if not session.id:
        return

    with session_lock(session=session):
        close_agent_prompts(session=session, agent=agent_of(event=event))
        refresh_session_state(session=session)


def record_prompt_submitted(session: Session) -> None:
    """
    Mark the session busy on a new prompt, closing every open prompt.

    The user can only submit at the input box, which a permission dialog
    covers, so any prompt still on file is stale.

    :param session: Claude session the prompt went to.
    """
    if not session.id:
        return

    with session_lock(session=session):
        shutil.rmtree(session.waiting_dir, ignore_errors=True)
        record_turn(session=session, turn="busy")
        refresh_session_state(session=session)


def end_main_turn(session: Session) -> None:
    """
    Mark the turn ready and close the main thread's prompts, leaving any subagent's open.

    Background subagents outlive the main thread's turn, so a prompt one of
    them raised still waits on the user. Call with the session lock held.

    :param session: Claude session whose turn ended.
    """
    close_agent_prompts(session=session, agent=MAIN_AGENT)
    record_turn(session=session, turn="ready")
    refresh_session_state(session=session)


def stop_fingerprint(event: dict[str, Any]) -> str:
    """
    Returns a fingerprint of the stop, the same for every Stop hook that sees it.

    :param event: Stop hook payload, which each parallel Stop hook receives unchanged.
    :return: Hex digest of the stopping message.
    """
    return hashlib.sha256((event.get("last_assistant_message") or "").encode()).hexdigest()


def record_stop(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Mark the session ready once its turn ends, unless a sibling Stop hook blocked this stop.

    :param session: Claude session the state is filed under.
    :param event: Stop hook payload.
    """
    if not session.id:
        return

    with session_lock(session=session):
        try:
            blocked = session.stop_blocked_file.read_text()
        except OSError:
            blocked = ""

        if blocked == stop_fingerprint(event=event):
            return

        end_main_turn(session=session)


def record_stop_blocked(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Mark the session busy again when a Stop hook sends Claude back to work.

    The blocking hooks call this themselves (event "StopBlocked"), since no
    event fires when Claude resumes. The fingerprint stops this session's own
    Stop handler, running in parallel, from writing "ready" after it.

    :param session: Claude session the state is filed under.
    :param event: The Stop hook payload the blocking hook received.
    """
    if not session.id:
        return

    with session_lock(session=session):
        session.stop_blocked_file.write_text(stop_fingerprint(event=event))
        record_turn(session=session, turn="busy")
        refresh_session_state(session=session)


def forget_session(session: Session) -> None:
    """
    Delete the session's state, prompt and parent records, so its page dot goes back to no session.

    Sets the window record aside rather than deleting it: the cleanup claude_run
    runs once claude exits still needs the window id to minimize the right window.

    :param session: Claude session whose records to delete.
    """
    if not session.id:
        return

    withdraw_notification(session=session)
    reset_background()
    session.state_file.unlink(missing_ok=True)
    session.turn_file.unlink(missing_ok=True)
    shutil.rmtree(session.waiting_dir, ignore_errors=True)
    session.stop_blocked_file.unlink(missing_ok=True)
    session.lock_file.unlink(missing_ok=True)

    # Log the window record going aside, so a dot gone gray traces back to the session end that caused it.
    if session.window_file.exists():
        session.window_file.replace(session.closed_window_file)
        log(f"set aside window record for session {session.id}")
    session.parent_file.unlink(missing_ok=True)


def boot_time() -> float:
    """
    Returns when this machine last booted, in seconds since the epoch.

    Counts through sleep: macOS's `CLOCK_MONOTONIC` keeps running while asleep,
    where Linux pauses it and needs `CLOCK_BOOTTIME` instead.
    """
    if hasattr(time, "CLOCK_BOOTTIME"):
        clock = time.CLOCK_BOOTTIME
    else:
        clock = time.CLOCK_MONOTONIC

    return time.time() - time.clock_gettime(clock)


def created_at(path: Path) -> float:
    """
    Returns when a file or folder was created, in seconds since the epoch.

    Falls back to the last change time where the file system keeps no birth
    time (Linux's `stat`).

    :param path: File or folder to read (e.g. a session's `.window` record).
    """
    stat = path.lstat()

    if hasattr(stat, "st_birthtime"):
        return stat.st_birthtime

    return stat.st_ctime


def forget_records_from_before_boot() -> None:
    """
    Delete every record and log in `STATE_DIR` created before the last boot.

    Clears out what a reboot ended, the way a `/tmp` folder empties at boot,
    since `STATE_DIR` sits outside `/tmp` to keep the nightly temp-file cleaner
    off the records of sessions left open for days. A record that outlived its
    session would otherwise give a page dot to a window id macOS may reuse.
    """
    if not STATE_DIR.is_dir():
        return

    booted_at = boot_time()
    for path in STATE_DIR.iterdir():
        if created_at(path=path) >= booted_at:
            continue
        elif path.is_symlink():
            path.unlink(missing_ok=True)
        elif path.is_dir():
            shutil.rmtree(path, ignore_errors=True)
        else:
            path.unlink(missing_ok=True)


def record_notification_state(
    session: Session,
    event: dict[str, Any],
) -> None:
    """
    Record the state a notification puts the session in, by its `notification_type`.

    A prompt the user has to answer is a decision; the idle notice only means
    the turn is over. Other notifications (e.g. "auth_success") leave the state alone.
    A permission prompt's `PermissionRequest` already filed it under the right
    agent, so a notification only files a prompt when nothing else is open (e.g.
    an MCP elicitation, which raises no tool event first).

    :param session: Claude session the state is filed under.
    :param event: Notification hook payload.
    """
    if not session.id:
        return

    state = NOTIFICATION_STATES.get(event.get("notification_type", ""))

    if state is None:
        return

    with session_lock(session=session):
        if state == "ready":
            end_main_turn(session=session)
        elif open_prompts(session=session):
            refresh_session_state(session=session)
        else:
            open_prompt(session=session, agent=agent_of(event=event), prompt=NOTIFICATION_PROMPT)
            refresh_session_state(session=session)
