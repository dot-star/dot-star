#!/usr/bin/env python3
"""
PreToolUse hook: ask before an Edit or Write lands in the session repo's main checkout.

Gathers the git state of the edited file and the session's working directory,
reads the current request's prompts for an `nw`/`nwt` waiver, then hands the decision to
`ask_when_edit_skips_worktree_rules.py`. Asks rather than denies, since a
waiver phrased some other way is still the user's call to make.

Usage:
    Wired in settings.json as a PreToolUse hook with a Write|Edit matcher.
"""

import json
import os
import subprocess
import sys
from typing import Any

from ask_when_edit_skips_worktree_rules import Checkout
from ask_when_edit_skips_worktree_rules import ask_reason
from ask_when_edit_skips_worktree_rules import edited_paths
from ask_when_edit_skips_worktree_rules import has_foreign_edits
from ask_when_edit_skips_worktree_rules import is_hammerspoon_path
from ask_when_edit_skips_worktree_rules import is_waived
from ask_when_edit_skips_worktree_rules import porcelain_paths
from transcript_entries import load_entries
from transcript_entries import tool_uses
from transcript_entries import user_prompts


def nearest_existing_dir(path: str) -> str | None:
    """
    Returns the closest directory at or above a path that exists.

    :param path: Absolute path, possibly to a file not yet written.
    :return: The directory, or None when nothing on the way up exists.
    """
    candidate = path
    while candidate and not os.path.isdir(candidate):
        parent = os.path.dirname(candidate)
        if parent == candidate:
            return None

        candidate = parent

    return candidate or None


def checkout_of(directory: str) -> Checkout | None:
    """
    Returns the git checkout a directory sits in.

    :param directory: Existing directory.
    :return: The checkout, or None outside a git repository.
    """
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                directory,
                "rev-parse",
                "--path-format=absolute",
                "--git-common-dir",
                "--git-dir",
                "--show-toplevel",
            ],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None

    lines = result.stdout.splitlines()
    if result.returncode != 0 or len(lines) != 3:
        return None

    return Checkout(
        common_dir=os.path.realpath(lines[0]),
        git_dir=os.path.realpath(lines[1]),
        top_level=os.path.realpath(lines[2]),
    )


def pending_paths(top_level: str) -> list[str] | None:
    """
    Returns the files a checkout holds uncommitted changes to.

    :param top_level: Checkout root.
    :return: Their resolved absolute paths, or None when `git status` can't run.
    """
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                top_level,
                "status",
                "--porcelain",
                "--untracked-files=all",
                "-z",
            ],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None

    if result.returncode != 0:
        return None

    return [os.path.realpath(path) for path in porcelain_paths(result.stdout, top_level=top_level)]


def is_ignored(
    top_level: str,
    file_path: str,
) -> bool:
    """
    Returns whether git ignores a file, so a worktree never gets a copy of it.

    :param top_level: Root of the checkout holding the file.
    :param file_path: Absolute, resolved path of the file.
    :return: True for an ignored file; False for a tracked one, or when git can't say.
    """
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                top_level,
                "check-ignore",
                "--quiet",
                "--",
                file_path,
            ],
            capture_output=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return False

    return result.returncode == 0


def main() -> None:
    """Read the hook payload on stdin and print an ask decision when the edit skips the worktree."""
    try:
        payload: dict[str, Any] = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    tool_input = payload.get("tool_input")
    cwd = payload.get("cwd")
    if not isinstance(tool_input, dict) or not isinstance(cwd, str):
        return

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str) or not os.path.isabs(file_path):
        return

    resolved_path = os.path.realpath(file_path)
    target_dir = nearest_existing_dir(os.path.dirname(resolved_path))
    if target_dir is None:
        return

    target = checkout_of(target_dir)
    if target is None:
        return

    session = checkout_of(cwd)
    if session is None:
        return

    transcript_path = payload.get("transcript_path")
    entries = load_entries(transcript_path) if isinstance(transcript_path, str) else []

    # Check the main checkout's state only for a Hammerspoon edit, the one case it decides.
    main_checkout_dirty = False
    if is_hammerspoon_path(target, resolved_path):
        main_checkout_dirty = has_foreign_edits(
            pending_paths(target.top_level),
            own_edits=edited_paths(tool_uses(entries)),
        )

    reason = ask_reason(
        target=target,
        session=session,
        file_path=resolved_path,
        waived=is_waived(user_prompts(entries)),
        main_checkout_dirty=main_checkout_dirty,
    )
    if reason is None:
        return
    elif is_ignored(top_level=target.top_level, file_path=resolved_path):
        # Allow an ignored file, since an edit to a worktree's copy could never land.
        return

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "ask",
                "permissionDecisionReason": reason,
            }
        },
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
