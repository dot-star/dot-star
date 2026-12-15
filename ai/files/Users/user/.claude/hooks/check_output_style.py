#!/usr/bin/env python3
"""
Stop hook: send a reply back when it breaks the mechanical Output rules in `~/.claude/CLAUDE.md`.

The rules themselves live in `check_output_style_rules.py`; this script only
gathers what they need from outside the reply (the turn's Bash calls in the
transcript, the session objective file), blocks on the blocking hits and logs
every hit to `<session dir>/output_style_hits.jsonl` so a report-only rule can
be judged before it's promoted.

The objective reminder fires once per session: a marker in the session dir
records that it went out, so a session that skips the objective isn't nagged
on every turn.

Usage:
    Wired as a Stop hook in settings.json; reads the hook payload as JSON on
    stdin and prints a block decision on stdout when a blocking rule fires.

Example:
    echo '{"last_assistant_message": "Built it, and shipped it."}' | check_output_style.py
"""

import json
import subprocess
import sys
from collections.abc import Sequence
from dataclasses import asdict
from pathlib import Path
from typing import Any

from align_menu_parens import align_menu_parens
from check_output_style_rules import RULE_MODES
from check_output_style_rules import Hit
from check_output_style_rules import build_reason
from check_output_style_rules import find_hits
from check_output_style_rules import group_menu_lines
from check_output_style_rules import is_print_mode
from check_output_style_rules import split_by_mode
from check_output_style_rules import strip_fences
from check_output_style_rules import turn_ran_pbcopy
from claude_session_dir import claude_session_dir

OBJECTIVE_REMINDED_MARKER = "objective_reminded"
HITS_LOG = "output_style_hits.jsonl"


def read_transcript(transcript_path: str) -> list[dict[str, Any]]:
    """
    Returns the parsed lines of the session transcript, skipping any that don't parse.

    :param transcript_path: Path from the hook payload, or "" when it carried none.
    :return: Transcript entries, oldest first; empty when the file is missing.
    """
    entries: list[dict[str, Any]] = []
    if not transcript_path:
        return entries

    try:
        lines = Path(transcript_path).read_text(encoding="utf-8").splitlines()
    except OSError:
        return entries

    for line in lines:
        try:
            entries.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return entries


def is_unsaved_print_run(transcript_path: str) -> bool:
    """
    Returns whether the payload names a transcript that was never written.

    A `--no-session-persistence` print run gets a transcript path but writes no
    file; a payload with no path at all stays checked.

    :param transcript_path: Path from the hook payload, or "" when it carried none.
    :return: True when a path was given and no file sits there.
    """
    if not transcript_path:
        return False
    else:
        return not Path(transcript_path).exists()


def objective_needs_reminder(session_dir: Path | None) -> bool:
    """
    Returns whether the session objective file is missing and no reminder went out yet.

    :param session_dir: The session's tmp dir, or None when the payload had no session id.
    :return: True when the reply should be sent back to write the objective.
    """
    if session_dir is None or not session_dir.is_dir() or (session_dir / "objective").exists():
        return False
    else:
        return not (session_dir / OBJECTIVE_REMINDED_MARKER).exists()


def log_hits(
    session_dir: Path | None,
    hits: Sequence[Hit],
) -> None:
    """
    Appends every hit, blocking or not, to the session's hit log.

    :param session_dir: The session's tmp dir, or None when the payload had no session id.
    :param hits: Hits from `find_hits`.
    """
    if session_dir is None or not session_dir.is_dir():
        return

    with (session_dir / HITS_LOG).open("a", encoding="utf-8") as log:
        for hit in hits:
            log.write(json.dumps({**asdict(hit), "mode": RULE_MODES[hit.rule]}) + "\n")


def padded_menu_rows(
    message: str,
    hits: Sequence[Hit],
) -> list[str]:
    """
    Returns every menu `align_menu_parens` repads, whole, so the block hands Claude the fix to copy.

    :param message: The reply the hook checked.
    :param hits: Blocking hits; rows come back only when one is `menu_paren_misaligned`.
    :return: Each repadded menu's rows in reply order, a blank line between menus.
    """
    if not any(hit.rule == "menu_paren_misaligned" for hit in hits):
        return []

    # Pad the same fence-free text the menu rule checked, so a fenced example never shows up as a fix.
    drafted = strip_fences(text=message).split("\n")
    padded = align_menu_parens(text="\n".join(drafted)).split("\n")
    rows: list[str] = []
    for menu in group_menu_lines(lines=drafted):
        if all(drafted[index] == padded[index] for index in menu):
            continue
        elif rows:
            rows.append("")

        rows += [padded[index] for index in menu]
    return rows


def main() -> int:
    """Checks the last reply and prints a block decision when a blocking rule fires."""
    try:
        payload: dict[str, Any] = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0

    # Skip re-checking once Claude is already re-running after a Stop block.
    if payload.get("stop_hook_active"):
        return 0

    message = payload.get("last_assistant_message") or ""
    if not message:
        return 0

    # Skip a scripted print run, whose reply a caller parses rather than a person reads.
    transcript_path = payload.get("transcript_path") or ""
    entries = read_transcript(transcript_path=transcript_path)
    if is_unsaved_print_run(transcript_path=transcript_path) or is_print_mode(entries=entries):
        return 0

    session_dir = claude_session_dir(session_id=payload.get("session_id") or "")
    hits = find_hits(
        text=message,
        ran_pbcopy=turn_ran_pbcopy(entries=entries),
        objective_missing=objective_needs_reminder(session_dir=session_dir),
    )
    if not hits:
        return 0

    log_hits(session_dir=session_dir, hits=hits)
    blocking, _reported = split_by_mode(hits=hits, modes=RULE_MODES)
    if not blocking:
        return 0

    if any(hit.rule == "objective_missing" for hit in blocking) and session_dir is not None:
        (session_dir / OBJECTIVE_REMINDED_MARKER).touch()

    # Mark the session busy for the page dots; no hook fires when Claude goes back to work.
    subprocess.run(
        [str(Path(__file__).with_name("announce_window_state.py")), "StopBlocked"],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        check=False,
    )
    reason = build_reason(
        hits=blocking,
        padded_rows=padded_menu_rows(message=message, hits=blocking),
    )
    print(json.dumps({"decision": "block", "reason": reason}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
