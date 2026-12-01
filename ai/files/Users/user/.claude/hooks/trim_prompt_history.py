#!/usr/bin/env python3
"""
Trim Claude Code's prompt history to the most recent entries.

`~/.claude/history.jsonl` feeds the prompt's Up-arrow and Ctrl+R recall and
grows without bound: `cleanupPeriodDays` sweeps session transcripts but never
this file. Runs as a `SessionStart` hook and rewrites the file through a temp
file plus rename, so a reader never sees it half-written.

Usage: trim_prompt_history.py
"""

import os
import tempfile
from pathlib import Path

# Keep only the prompts Up-arrow and Ctrl+R actually get used to recall.
# Drop the rest: they're never reached for and only slow the search.
MAX_ENTRIES = 100

HISTORY_FILE = Path.home() / ".claude" / "history.jsonl"


def trim_history(
    history_file: Path,
    max_entries: int,
) -> int:
    """
    Rewrite the history file keeping only its last `max_entries` lines.

    Leaves the file untouched when it's missing or already within the cap.

    :param history_file: JSON Lines history file, oldest entry first.
    :param max_entries: Number of most recent entries to keep (e.g. 100).
    :return: Number of entries dropped.
    """
    if not history_file.exists():
        return 0

    lines = history_file.read_text(encoding="utf-8").splitlines(keepends=True)
    if len(lines) <= max_entries:
        return 0

    kept = lines[-max_entries:]
    file_descriptor, temp_path = tempfile.mkstemp(
        dir=history_file.parent,
        prefix=f".{history_file.name}.",
    )
    with os.fdopen(file_descriptor, "w", encoding="utf-8") as handle:
        handle.writelines(kept)

    os.chmod(temp_path, history_file.stat().st_mode)
    os.replace(temp_path, history_file)
    return len(lines) - max_entries


def main() -> None:
    trim_history(
        history_file=HISTORY_FILE,
        max_entries=MAX_ENTRIES,
    )


if __name__ == "__main__":
    main()
