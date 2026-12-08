#!/usr/bin/env python3
"""
UserPromptSubmit hook: save the checkout's pending paths when a prompt hands them all over to commit.

A `ca` prompt asks the session to commit edits it never made, which the
`git add` check in `block_rule_breaking_tool_calls.py` would otherwise
question one by one. Saving the paths pending at that moment lets the check
trust exactly those, while a file the user starts editing afterward still
prompts. A second `ca` adds to the list.

Usage:
    Wired in settings.json as a UserPromptSubmit hook.
"""

import json
import subprocess
import sys

from record_pending_paths_when_commit_all_requested_rules import asks_to_commit_all
from record_pending_paths_when_commit_all_requested_rules import handed_over_paths_file
from record_pending_paths_when_commit_all_requested_rules import paths_from_porcelain
from record_pending_paths_when_commit_all_requested_rules import repository_root


def run_git(
    cwd: str,
    arguments: list[str],
) -> str | None:
    """
    Runs a git command in a directory and returns its stdout, or None when it fails.

    :param cwd: Directory to run in.
    :param arguments: Words after `git` (e.g. `["status", "--porcelain"]`).
    :return: Stdout, or None outside a repository or on any git error.
    """
    try:
        result = subprocess.run(
            ["git", "-C", cwd, *arguments],
            capture_output=True,
            text=True,
            check=False,
        )
    except OSError:
        return None

    if result.returncode != 0:
        return None

    return result.stdout


def main() -> None:
    """Read the hook payload on stdin and save the pending paths when the prompt hands them over."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return

    if not isinstance(payload, dict):
        return

    prompt = payload.get("prompt")
    cwd = payload.get("cwd")
    session_id = payload.get("session_id")
    if not isinstance(prompt, str):
        return
    elif not asks_to_commit_all(prompt=prompt):
        return
    elif not isinstance(cwd, str):
        return
    elif not isinstance(session_id, str):
        return

    target = handed_over_paths_file(session_id=session_id)
    if target is None:
        return

    prefix = run_git(cwd=cwd, arguments=["rev-parse", "--show-prefix"])
    if prefix is None:
        return

    status = run_git(cwd=cwd, arguments=["status", "--porcelain", "-z", "--untracked-files=all"])
    if status is None:
        return

    root = repository_root(cwd=cwd, prefix=prefix.strip())
    lines = [f"{root / path}\n" for path in paths_from_porcelain(output=status)]
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open(mode="a") as handle:
        handle.writelines(lines)


if __name__ == "__main__":
    main()
