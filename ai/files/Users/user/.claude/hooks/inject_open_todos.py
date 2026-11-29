#!/usr/bin/env python3
"""
SessionStart hook: point a new session at the repo's top open todos.

Open todos otherwise show only when asked (the `todo` shorthand), so a fresh
session never learns they exist. On a fresh start (never a resume or compact,
which would re-pitch a session mid-task), read the repo's todo files, keep the
open entries labeled P2 or better and inject a short note: the count, the top
few heads and how the first reply should mention them. Stay silent when no
entry qualifies.

Todo files resolve the way banking does (`ai/contexts/todo-banking.md`): a repo
the personal todo map lists reads its mapped workspace; any other repo reads its
tracked `todo.md` files, minus the workspaces the map assigns to another repo.

An entry is a top-level `- ` bullet followed by an indented `P#` line. A `- [x]`
head is done and skipped; a checkbox with no label is a checklist item, not a
todo.

Usage:
    Wired as a SessionStart hook in settings.json; reads the hook payload as
    JSON on stdin and prints the injected context on stdout. Set
    `CLAUDE_CONTEXTS_DIR` to read the todo map from another checkout.

Example:
    echo '{"source": "startup", "cwd": "."}' | inject_open_todos.py
"""

import json
import os
import re
import subprocess
import sys
from collections.abc import Iterable
from collections.abc import Mapping
from dataclasses import dataclass
from typing import Any

MAP_NAME = "private-todo-map.md"
TODO_FILE_NAME = "todo.md"

# Surface only what's due soon; P3 and below would turn the note into a backlog dump.
MAX_PRIORITY = 2

# Name a few picks, enough to choose from without crowding the first reply.
SHOWN_ENTRIES = 3

# Cap each head: older entries pack their whole detail into the head line.
HEAD_CHARS = 100

# Sort an entry with no severity label after every labeled one.
UNLABELED_SEVERITY = 9

HEAD_PATTERN = re.compile(r"^- (\[[ x]\] )?(.+)$")
LABEL_PATTERN = re.compile(r"^\s+([PS])([0-5])\s*$")
MAP_ROW_PATTERN = re.compile(r"^\|\s*`([^`]+)`.*\|\s*`([^`]+)`\s*\|\s*$")


@dataclass
class Entry:
    """One open, labeled todo entry."""

    head: str
    priority: int
    severity: int
    path: str
    line: int


def parse_entries(
    path: str,
    text: str,
) -> list[Entry]:
    """
    Parses the open, priority-labeled entries out of one todo file.

    :param path: Path to report for each entry.
    :param text: The todo file's contents.
    :return: Entries whose head isn't checked off and that carry a `P#` line.
    """
    entries: list[Entry] = []
    head = ""
    head_line = 0
    is_open = False
    labels: dict[str, int] = {}

    def close_entry() -> None:
        if not is_open or "P" not in labels:
            return
        else:
            entries.append(
                Entry(
                    head=head,
                    priority=labels["P"],
                    severity=labels.get("S", UNLABELED_SEVERITY),
                    path=path,
                    line=head_line,
                )
            )

    for number, line in enumerate(text.splitlines(), start=1):
        head_match = HEAD_PATTERN.match(line)
        label_match = LABEL_PATTERN.match(line)
        if head_match:
            close_entry()
            checkbox = head_match.group(1)
            head = head_match.group(2).strip()
            head_line = number
            is_open = checkbox != "[x] "
            labels = {}
        elif label_match:
            labels[label_match.group(1)] = int(label_match.group(2))
        elif line and not line[0].isspace():
            close_entry()
            is_open = False
            labels = {}
    close_entry()
    return entries


def read_map(map_path: str) -> dict[str, str]:
    """
    Reads the personal todo map into a repo-to-workspace lookup.

    :param map_path: Path to the map doc; a missing doc maps nothing.
    :return: Real path of each mapped repo to the real path of its todo file.
    """
    if not os.path.isfile(map_path):
        return {}
    workspace_by_repo: dict[str, str] = {}
    with open(map_path, encoding="utf-8") as map_file:
        for line in map_file:
            row = MAP_ROW_PATTERN.match(line.strip())
            if not row:
                continue
            repo = os.path.realpath(os.path.expanduser(row.group(1)))
            workspace = os.path.realpath(os.path.expanduser(row.group(2)))
            workspace_by_repo[repo] = workspace
    return workspace_by_repo


def git_output(
    cwd: str,
    args: Iterable[str],
) -> str | None:
    """
    Runs a git command and returns its stripped stdout.

    :param cwd: Directory to run git in.
    :param args: Arguments after `git`.
    :return: The output, or None when git fails (e.g. not a repo).
    """
    result = subprocess.run(
        ["git", "-C", cwd, *args],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        return None
    return result.stdout.strip()


def resolve_todo_files(
    cwd: str,
    workspace_by_repo: Mapping[str, str],
) -> tuple[str, list[str]]:
    """
    Finds the todo files a session started in `cwd` should read.

    :param cwd: The session's starting directory.
    :param workspace_by_repo: The personal todo map, from `read_map`.
    :return: The directory to report paths against, then the todo files.
    """
    top_level = git_output(cwd=cwd, args=["rev-parse", "--show-toplevel"])
    if top_level is None:
        return cwd, []

    # Look the repo up by its main checkout, so a worktree finds the same mapping.
    common_dir = git_output(cwd=cwd, args=["rev-parse", "--path-format=absolute", "--git-common-dir"])
    main_root = os.path.realpath(os.path.dirname(common_dir or top_level))
    if main_root in workspace_by_repo:
        workspace = workspace_by_repo[main_root]
        if os.path.isfile(workspace):
            return os.path.dirname(workspace), [workspace]
        else:
            return top_level, []

    listed = git_output(cwd=top_level, args=["ls-files", "-z", TODO_FILE_NAME, f"*/{TODO_FILE_NAME}"])
    other_workspaces = set(workspace_by_repo.values())
    paths: list[str] = []
    for relative in (listed or "").split("\0"):
        if not relative:
            continue
        path = os.path.join(top_level, relative)
        if os.path.realpath(path) in other_workspaces:
            continue
        paths.append(path)
    return top_level, paths


def shorten(head: str) -> str:
    """
    Trims a head line to `HEAD_CHARS`.

    :param head: The entry's head text.
    :return: The head, cut at a word boundary and marked when it ran long.
    """
    if len(head) <= HEAD_CHARS:
        return head
    return head[:HEAD_CHARS].rsplit(" ", 1)[0] + "..."


def build_context(
    entries: Iterable[Entry],
    base_dir: str,
) -> str | None:
    """
    Renders the note injected at session start.

    :param entries: Every open, labeled entry in the session's todo files.
    :param base_dir: Directory each entry's path is reported against.
    :return: The note, or None when no entry is P2 or better.
    """
    due = [entry for entry in entries if entry.priority <= MAX_PRIORITY]
    if not due:
        return None
    due.sort(key=lambda entry: (entry.priority, entry.severity, entry.path, entry.line))
    count = len(due)
    noun = "todo" if count == 1 else "todos"
    lines = [
        f"Open todos: {count} labeled P{MAX_PRIORITY} or better in this repo's todo files. Top picks:",
    ]
    for entry in due[:SHOWN_ENTRIES]:
        relative = os.path.relpath(entry.path, base_dir)
        severity = "" if entry.severity == UNLABELED_SEVERITY else f" S{entry.severity}"
        lines.append(f"- P{entry.priority}{severity}: {shorten(entry.head)} ({relative}:{entry.line})")
    lines.append(
        "In the first reply only: when the first prompt asks for something else, answer it, "
        f"then close with one line: 📋 {count} open {noun} at P{MAX_PRIORITY} or better; say `todo` to see them. "
        "When the first prompt is open-ended (a greeting, what's next), offer the top picks instead."
        ""
    )
    return "\n".join(lines)


def main() -> None:
    """Reads the hook payload and prints the note for a fresh session."""
    try:
        payload: dict[str, Any] = json.load(sys.stdin)
    except json.JSONDecodeError:
        return
    if payload.get("source") != "startup":
        return
    cwd = payload.get("cwd") or os.getcwd()
    contexts_dir = os.environ.get("CLAUDE_CONTEXTS_DIR", os.path.expanduser("~/.dot-star/ai/contexts"))
    workspace_by_repo = read_map(map_path=os.path.join(contexts_dir, MAP_NAME))
    base_dir, paths = resolve_todo_files(cwd=cwd, workspace_by_repo=workspace_by_repo)
    entries: list[Entry] = []
    for path in paths:
        with open(path, encoding="utf-8") as todo_file:
            entries.extend(parse_entries(path=path, text=todo_file.read()))
    context = build_context(entries=entries, base_dir=base_dir)
    if context is None:
        return
    output = {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": context}}
    print(json.dumps(output))


if __name__ == "__main__":
    main()
