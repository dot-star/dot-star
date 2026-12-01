#!/usr/bin/env python3
"""
Trim Claude Code's prompt history to the `cleanupPeriodDays` window.

`~/.claude/history.jsonl` feeds the prompt's Up-arrow and Ctrl+R recall and
grows without bound: Claude Code's sweep prunes it by `cleanupPeriodDays`
only for some accounts (see "Kept until you delete them" in
https://code.claude.com/docs/en/claude-directory). Runs as a `SessionStart`
hook and applies that same prune here, rewriting the file through a temp file
plus rename so a reader never sees it half-written.

Usage: trim_prompt_history.py
"""

import json
import os
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

# Keep a short recall window when `cleanupPeriodDays` is unset.
# Drop older prompts: they're rarely reached for, unlike transcripts.
DEFAULT_CLEANUP_PERIOD_DAYS = 14

HISTORY_FILE = Path.home() / ".claude" / "history.jsonl"
SETTINGS_FILE = Path.home() / ".claude" / "settings.json"


def read_cleanup_period_days(settings_file: Path) -> int:
    """
    Returns the `cleanupPeriodDays` the user settings set.

    :param settings_file: Claude Code user settings (e.g. `~/.claude/settings.json`).
    :return: Retention window in days, or `DEFAULT_CLEANUP_PERIOD_DAYS` when unset.
    """
    settings: dict[str, Any] = json.loads(settings_file.read_text(encoding="utf-8"))
    return settings.get("cleanupPeriodDays", DEFAULT_CLEANUP_PERIOD_DAYS)


def is_recent(
    line: str,
    cutoff_ms: float,
) -> bool:
    """
    Returns whether a history line should survive the trim.

    Keeps a line it can't date, so a format change never wipes the history.

    :param line: One JSON Lines history entry.
    :param cutoff_ms: Epoch milliseconds; entries stamped earlier are dropped.
    :return: True when the line stays.
    """
    try:
        entry: dict[str, Any] = json.loads(line)
    except json.JSONDecodeError:
        return True

    timestamp = entry.get("timestamp")
    if not isinstance(timestamp, int | float):
        return True

    return timestamp >= cutoff_ms


def trim_history(
    history_file: Path,
    cleanup_period_days: int,
    now: float,
) -> int:
    """
    Rewrite the history file dropping entries older than the retention window.

    Leaves the file untouched when it's missing or holds nothing to drop.

    :param history_file: JSON Lines history file, oldest entry first.
    :param cleanup_period_days: Retention window in days (e.g. 3).
    :param now: Current time in epoch seconds (e.g. `time.time()`).
    :return: Number of entries dropped.
    """
    if not history_file.exists():
        return 0

    cutoff_ms = (now - cleanup_period_days * 86400) * 1000
    lines = history_file.read_text(encoding="utf-8").splitlines(keepends=True)
    kept: list[str] = []
    for line in lines:
        if is_recent(line=line, cutoff_ms=cutoff_ms):
            kept.append(line)

    dropped = len(lines) - len(kept)
    if dropped == 0:
        return 0

    file_descriptor, temp_path = tempfile.mkstemp(
        dir=history_file.parent,
        prefix=f".{history_file.name}.",
    )
    with os.fdopen(file_descriptor, "w", encoding="utf-8") as handle:
        handle.writelines(kept)

    os.chmod(temp_path, history_file.stat().st_mode)
    os.replace(temp_path, history_file)
    return dropped


def main() -> None:
    # Report a failed trim on one line and exit 2: `SessionStart` can't block,
    # so that's its loudest notice. Catch unreadable files, bad JSON and a
    # non-numeric `cleanupPeriodDays`.
    try:
        trim_history(
            history_file=HISTORY_FILE,
            cleanup_period_days=read_cleanup_period_days(settings_file=SETTINGS_FILE),
            now=time.time(),
        )
    except (OSError, TypeError, ValueError) as error:
        print(f"Prompt history not trimmed: {error}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
