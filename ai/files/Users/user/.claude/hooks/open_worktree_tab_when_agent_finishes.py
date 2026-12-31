#!/usr/bin/env python3
"""
Open a finished subagent's worktree in a background tab of the session's window.

A subagent given its own worktree leaves its edits there, out of sight of the
session's window. This opens a tab in that worktree, where the shell's
first-prompt `s` lists what changed, and leaves the selected tab selected.

Wired in settings.json so each event runs this script with the event name as
argv[1] and the event's JSON payload on stdin:

  SubagentStop     -> queue the agent's worktree, then open the queue.
  UserPromptSubmit -> open whatever is still queued.
  SessionEnd       -> delete the queue, so ended sessions leave none behind.

The queue holds a worktree while the session's window isn't in front, since
opening a tab there pulls its Space forward. The next prompt typed in the window
opens it.

Skipped, so a tab always has something to review:

  - An agent without its own worktree.
  - A worktree with no uncommitted changes and no commits of its own.
  - A worktree another terminal of the window already sits in, since an agent
    stops once per resume.

Ghostty only: other emulators lack the scripting to open a tab. A failure must
never break Claude, so each fails soft and is recorded to the log it shares with
`open_status_on_commit_menu.py`:

  tail -f ~/.cache/claude-state-hook/open_status.log
"""

import fcntl
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any

from find_ghostty_window_by_tty import ghostty_window_for_tty
from open_status_on_commit_menu import front_window_id
from open_status_on_commit_menu import log
from open_status_on_commit_menu import run_osascript
from terminal_tty import STATE_DIR
from terminal_tty import controlling_tty

# Compare against each terminal's directory, so a worktree already open gets no second tab.
OPEN_TABS_SCRIPT = """
on run argv
    set windowId to item 1 of argv
    set claudeTty to item 2 of argv
    set openedCount to 0
    tell application "Ghostty"
        set targetWindow to item 1 of (every window whose id is windowId)
        set previousTab to selected tab of targetWindow
        repeat with worktreeDir in items 3 thru -1 of argv
            set worktreePath to worktreeDir as text
            set alreadyOpen to false
            repeat with openTerminal in terminals of targetWindow
                -- Skip claude's own terminal, which reports whichever worktree the session last named.
                if tty of openTerminal is not claudeTty then
                    if working directory of openTerminal is worktreePath then
                        set alreadyOpen to true
                    end if
                end if
            end repeat
            if not alreadyOpen then
                set surfaceConfig to new surface configuration
                set initial working directory of surfaceConfig to worktreePath
                new tab in targetWindow with configuration surfaceConfig
                set openedCount to openedCount + 1
            end if
        end repeat
        -- Hand focus back to the tab the new ones took it from.
        if openedCount > 0 then
            select tab previousTab
        end if
    end tell
    return "opened " & openedCount & " agent worktree tab(s) in window " & windowId
end run
"""


def queue_file(session_id: str) -> Path:
    """
    Returns the file listing the session's worktrees still waiting for a tab.

    :param session_id: Claude session id the queue is filed under.
    :return: Path of the queue, one worktree per line.
    """
    return STATE_DIR / f"{session_id}.agent_worktrees"


def agent_worktree(event: dict[str, Any]) -> str | None:
    """
    Returns the worktree a stopped subagent was given.

    Reads the metadata Claude Code keeps beside the agent's transcript rather
    than the payload's `cwd`, which names the session's own worktree for an
    agent that has none.

    :param event: SubagentStop payload parsed from stdin JSON, so its values are
        untyped (e.g. `{"agent_transcript_path": "/foo/agent-1234567.jsonl"}`).
    :return: Absolute worktree path, or None when the agent has none.
    """
    transcript = event.get("agent_transcript_path")

    if not transcript:
        log("SubagentStop payload names no agent transcript; worktree tab skipped")
        return None

    metadata_file = Path(transcript).with_suffix(".meta.json")

    try:
        metadata: dict[str, Any] = json.loads(metadata_file.read_text())
    except (OSError, ValueError) as error:
        log(f"read agent metadata failed: {error}; worktree tab skipped")
        return None

    return metadata.get("worktreePath")


def git_output(
    worktree: str,
    args: list[str],
) -> str:
    """
    Returns what a git command prints in a worktree, or "" when git fails there.

    :param worktree: Absolute worktree path.
    :param args: Arguments after `git` (e.g. `["status", "--porcelain"]`).
    :return: The command's stdout, stripped.
    """
    result = subprocess.run(
        ["git", "-C", worktree, *args],
        capture_output=True,
        text=True,
        check=False,
    )

    if result.returncode != 0:
        log(f"git {args[0]} in {worktree} failed (exit {result.returncode}): {result.stderr.strip()}")
        return ""

    return result.stdout.strip()


def has_work_to_review(worktree: str) -> bool:
    """
    Returns whether a worktree holds uncommitted changes or commits no other branch has.

    :param worktree: Absolute worktree path, which may since have been removed.
    :return: True when a tab there would have something to show.
    """
    if not os.path.isdir(worktree):
        return False
    elif git_output(worktree=worktree, args=["status", "--porcelain"]):
        return True

    branch = git_output(worktree=worktree, args=["branch", "--show-current"])

    # Leave the branch's own pushed copy out too, so pushing the work doesn't hide it.
    own_commit = git_output(
        worktree=worktree,
        args=[
            "rev-list",
            "--max-count=1",
            "HEAD",
            "--not",
            f"--exclude={branch}",
            "--branches",
            f"--exclude=*/{branch}",
            "--remotes",
        ],
    )

    return own_commit != ""


def open_tabs(worktrees: list[str]) -> bool:
    """
    Open a background tab per worktree, unless the session's window isn't in front.

    :param worktrees: Absolute worktree paths; none counts as handled.
    :return: True when the worktrees were handled, False when they should stay queued.
    """
    if not worktrees:
        return True

    tty = controlling_tty()

    if tty is None:
        log("no controlling tty; agent worktree tabs stay queued")
        return False

    window_id = ghostty_window_for_tty(tty=tty, log=log)

    if window_id is None:
        return False

    front_window = front_window_id()

    if front_window != window_id:
        log(f"window {window_id} not in front (front: {front_window}); agent worktree tabs stay queued")
        return False

    outcome = run_osascript(
        script=OPEN_TABS_SCRIPT,
        args=[window_id, tty, *worktrees],
        action="open agent worktree tabs",
    )

    if outcome is None:
        return False

    log(f"{outcome}: {', '.join(worktrees)}")
    return True


def open_queued(
    session_id: str,
    finished_worktree: str | None,
) -> None:
    """
    Add a worktree to the session's queue, then open every queued one worth a tab.

    :param session_id: Claude session id the queue is filed under.
    :param finished_worktree: Worktree of the agent that just stopped, or None
        to only open what's already queued.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)

    with open(queue_file(session_id=session_id), "a+") as queue:
        # Take turns, since agents finishing together would each reselect the other's new tab.
        fcntl.flock(queue, fcntl.LOCK_EX)
        queue.seek(0)
        candidates = queue.read().splitlines()

        if finished_worktree is not None:
            candidates.append(finished_worktree)

        worktrees: list[str] = []

        for candidate in candidates:
            if candidate in worktrees:
                continue
            elif has_work_to_review(worktree=candidate):
                worktrees.append(candidate)

        still_queued = [] if open_tabs(worktrees=worktrees) else worktrees
        lines: list[str] = []

        for worktree in still_queued:
            lines.append(f"{worktree}\n")

        queue.truncate(0)
        queue.writelines(lines)


def main() -> None:
    if os.environ.get("TERM_PROGRAM") != "ghostty":
        return

    event_name = sys.argv[1] if len(sys.argv) > 1 else ""

    try:
        event: dict[str, Any] = json.load(sys.stdin)
    except ValueError:
        event = {}

    session_id = event.get("session_id")

    if not session_id:
        return

    if event_name == "SubagentStop":
        worktree = agent_worktree(event=event)

        if worktree is not None:
            open_queued(session_id=session_id, finished_worktree=worktree)
    elif event_name == "UserPromptSubmit":
        # Skip the work on most prompts, where no agent has finished.
        if queue_file(session_id=session_id).exists():
            open_queued(session_id=session_id, finished_worktree=None)
    elif event_name == "SessionEnd":
        queue_file(session_id=session_id).unlink(missing_ok=True)


if __name__ == "__main__":
    main()
