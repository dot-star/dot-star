#!/usr/bin/env python3
"""
SessionStart hook: point a new session at the repo's top open todos.

Open todos otherwise show only when asked (the `todo` shorthand), so a fresh
session never learns they exist. On a fresh start (never a resume or compact,
which would re-pitch a session mid-task), read the repo's todo files, keep the
open entries labeled P2 or better and inject a short note: the count, the top
few heads and how the first reply should mention them. Stay silent when nothing
is due, unlabeled or ready to prune.

Count the checked-off entries too, so the first reply can offer the prune that
`todo-banking.md` calls for. Count an `[x]` only once it's committed: the prune
lands in its own commit after the work, never inside it.

Count the open `- [ ]` entries of a `todo.md` missing a label too, so an entry
typed by hand or added by a script still gets one. Other markdown is left out: a
bare checkbox there is usually a checklist step.

Todo files resolve the way banking does (`ai/contexts/todo-banking.md`): a repo
the personal todo map lists reads its mapped workspace; any other repo reads its
tracked `todo.md`, `CLAUDE.md` and `README.md` files, minus the workspaces the
map assigns to another repo. A `todo.md` counts whole; any other markdown counts
only inside a TODO heading's section, where banking writes. Code fences never
count, so a format example in a doc never reads as a todo.

An entry is a top-level `- ` bullet followed by an indented `P#` line. A `- [x]`
head is done and skipped; a checkbox with no label never counts as due.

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
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any

MAP_NAME = "private-todo-map.md"
TODO_FILE_NAME = "todo.md"

# Read the other files banking can write a TODO section into.
SECTIONED_FILE_NAMES = (
    "CLAUDE.md",
    "README.md",
)

# Surface only what's due soon; P3 and below would turn the note into a backlog dump.
MAX_PRIORITY = 2

# Name a few picks, enough to choose from without crowding the first reply.
SHOWN_ENTRIES = 3

# Cap each head: older entries pack their whole detail into the head line.
HEAD_CHARS = 100

# Sort an entry missing a label after every labeled one on that scale.
UNLABELED = 9

HEAD_PATTERN = re.compile(r"^- (\[[ x]\] )?(.+)$")
LABEL_PATTERN = re.compile(r"^\s+([PS])([0-5])\s*$")
HEADING_PATTERN = re.compile(r"^(#{1,6})\s+(.*?)\s*$")
FENCE_PATTERN = re.compile(r"^\s*(```|~~~)")
MAP_ROW_PATTERN = re.compile(r"^\|\s*`([^`]+)`.*\|\s*`([^`]+)`\s*\|\s*$")


@dataclass
class Entry:
    """One open todo entry; a scale it carries no label for reads `UNLABELED`."""

    head: str
    priority: int
    severity: int
    path: str
    line: int
    has_checkbox: bool


def scope_todo_text(
    path: str,
    text: str,
) -> str:
    """
    Blanks every line of a todo file that can't hold a todo entry.

    A `todo.md` is all todo; any other markdown holds todos only under a heading
    reading `todo` (any case), up to the next heading at its level or above.
    Fenced lines blank everywhere. Blanking rather than dropping keeps each
    entry's line number true to the file.

    :param path: The file the text came from; its name picks the scope.
    :param text: The file's contents.
    :return: The text with each out-of-scope line emptied.
    """
    is_whole_file = os.path.basename(path) == TODO_FILE_NAME
    in_fence = False
    section_level = 0
    scoped_lines: list[str] = []
    for line in text.splitlines():
        heading_match = HEADING_PATTERN.match(line)
        if FENCE_PATTERN.match(line):
            in_fence = not in_fence
            scoped_lines.append("")
            continue
        elif in_fence:
            scoped_lines.append("")
            continue
        elif heading_match is None:
            pass
        elif heading_match.group(2).lower() == "todo":
            section_level = len(heading_match.group(1))
        elif len(heading_match.group(1)) <= section_level:
            section_level = 0
        if is_whole_file or section_level > 0:
            scoped_lines.append(line)
        else:
            scoped_lines.append("")
    return "\n".join(scoped_lines)


def parse_open_entries(
    path: str,
    text: str,
) -> list[Entry]:
    """
    Parses every open entry out of one todo file, labeled or not.

    :param path: Path to report for each entry.
    :param text: The todo file's contents.
    :return: Entries whose head isn't checked off, in file order.
    """
    entries: list[Entry] = []
    head = ""
    head_line = 0
    is_open = False
    has_checkbox = False
    labels: dict[str, int] = {}

    def close_entry() -> None:
        if not is_open:
            return
        else:
            entries.append(
                Entry(
                    head=head,
                    priority=labels.get("P", UNLABELED),
                    severity=labels.get("S", UNLABELED),
                    path=path,
                    line=head_line,
                    has_checkbox=has_checkbox,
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
            has_checkbox = checkbox is not None
            labels = {}
        elif label_match:
            labels[label_match.group(1)] = int(label_match.group(2))
        elif line and not line[0].isspace():
            close_entry()
            is_open = False
            labels = {}
    close_entry()
    return entries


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
    for entry in parse_open_entries(path=path, text=text):
        if entry.priority == UNLABELED:
            continue
        entries.append(entry)
    return entries


def find_unlabeled_entries(
    path: str,
    text: str,
) -> list[Entry]:
    """
    Finds the open checkbox entries of a `todo.md` missing a priority or severity label.

    :param path: The todo file's path; any name but `todo.md` finds nothing.
    :param text: The file's contents, scoped by `scope_todo_text` or not.
    :return: Entries missing either label, in file order.
    """
    if os.path.basename(path) != TODO_FILE_NAME:
        return []
    unlabeled: list[Entry] = []
    for entry in parse_open_entries(path=path, text=scope_todo_text(path=path, text=text)):
        if not entry.has_checkbox:
            continue
        elif entry.priority == UNLABELED:
            unlabeled.append(entry)
        elif entry.severity == UNLABELED:
            unlabeled.append(entry)
    return unlabeled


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


def done_heads(text: str) -> set[str]:
    """
    Collects the heads of the checked-off entries in one todo file.

    :param text: The todo file's contents.
    :return: The head text of each `- [x]` bullet.
    """
    heads: set[str] = set()
    for line in text.splitlines():
        head_match = HEAD_PATTERN.match(line)
        if head_match is None or head_match.group(1) != "[x] ":
            continue
        heads.add(head_match.group(2).strip())
    return heads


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

    patterns: list[str] = []
    for name in (TODO_FILE_NAME, *SECTIONED_FILE_NAMES):
        patterns.extend([name, f"*/{name}"])
    listed = git_output(cwd=top_level, args=["ls-files", "-z", *patterns])
    other_workspaces = set(workspace_by_repo.values())
    paths: list[str] = []
    for relative in (listed or "").split("\0"):
        if not relative:
            continue
        path = os.path.join(top_level, relative)

        # Skip a tracked symlink whose target is missing (e.g. a file tree installed only on another machine).
        if not os.path.isfile(path) or os.path.realpath(path) in other_workspaces:
            continue
        paths.append(path)
    return top_level, paths


def count_committed_done(
    path: str,
    text: str,
) -> int:
    """
    Counts the checked-off entries a prune could sweep from one todo file.

    An entry counts only when HEAD already holds it checked off, so a box ticked
    in the uncommitted work never invites a prune into that work's commit.

    :param path: The todo file, read at HEAD in whichever repo holds its real path.
    :param text: The todo file's contents on disk, already scoped by `scope_todo_text`.
    :return: Entries checked off both on disk and at HEAD; 0 outside a repo.
    """
    real_path = os.path.realpath(path)
    committed = git_output(
        cwd=os.path.dirname(real_path),
        args=["show", f"HEAD:./{os.path.basename(real_path)}"],
    )
    if committed is None:
        return 0
    scoped_committed = scope_todo_text(path=path, text=committed)
    return len(done_heads(text=text) & done_heads(text=scoped_committed))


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
    done_by_path: Mapping[str, int],
    unlabeled: Sequence[Entry],
    base_dir: str,
) -> str | None:
    """
    Renders the note injected at session start.

    :param entries: Every open, labeled entry in the session's todo files.
    :param done_by_path: Committed checked-off entries per todo file, from `count_committed_done`.
    :param unlabeled: Every open entry missing a label, from `find_unlabeled_entries`.
    :param base_dir: Directory each entry's path is reported against.
    :return: The note, or None when nothing is P2 or better, awaits a prune or lacks a label.
    """
    due = [entry for entry in entries if entry.priority <= MAX_PRIORITY]
    sweepable = {path: count for path, count in done_by_path.items() if count > 0}
    if not due and not sweepable and not unlabeled:
        return None
    lines: list[str] = []
    closing_lines: list[str] = []
    if due:
        due.sort(key=lambda entry: (entry.priority, entry.severity, entry.path, entry.line))
        count = len(due)
        noun = "todo" if count == 1 else "todos"
        lines.append(
            f"Open todos: {count} labeled P{MAX_PRIORITY} or better in this repo's todo files. Top picks:",
        )
        for entry in due[:SHOWN_ENTRIES]:
            relative = os.path.relpath(entry.path, base_dir)
            severity = "" if entry.severity == UNLABELED else f" S{entry.severity}"
            lines.append(f"- P{entry.priority}{severity}: {shorten(entry.head)} ({relative}:{entry.line})")
        closing_lines.append(f"📋 {count} open {noun} at P{MAX_PRIORITY} or better; say `todo` to see them.")
    if sweepable:
        done_count = sum(sweepable.values())
        done_noun = "todo" if done_count == 1 else "todos"
        files = ", ".join(f"{os.path.relpath(path, base_dir)}: {count}" for path, count in sweepable.items())
        lines.append(
            f"Done todos: {done_count} checked-off {done_noun} already committed ({files}). "
            "On `s`, prune them in a forked background agent per the retire rule in "
            "`~/.dot-star/ai/contexts/todo-banking.md`."
            ""
        )
        closing_lines.append(f"🧹 {done_count} done {done_noun} ready to prune; reply **`[s]weep`** to sweep them.")
    if unlabeled:
        unlabeled_count = len(unlabeled)
        unlabeled_noun = "todo" if unlabeled_count == 1 else "todos"
        locations: list[str] = []
        for entry in unlabeled:
            locations.append(f"{os.path.relpath(entry.path, base_dir)}:{entry.line}")
        lines.append(
            f"Unlabeled todos: {unlabeled_count} open {unlabeled_noun} missing a `P#` or `S#` line "
            f"({', '.join(locations)}). On `la`, label each one in place per the label rule in "
            "`~/.dot-star/ai/contexts/todo-banking.md`."
            ""
        )
        closing_lines.append(
            f"🏷️ {unlabeled_count} {unlabeled_noun} missing a label; reply **`[la]bel`** to label them.",
        )
    lines.append(
        "In the first reply only: when the first prompt asks for something else, answer it, "
        "then close with one line each:"
        ""
    )
    lines.extend(closing_lines)
    if due:
        lines.append(
            "When the first prompt is open-ended (a greeting, what's next), offer the top picks instead of the 📋 line.",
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
    done_by_path: dict[str, int] = {}
    unlabeled: list[Entry] = []
    for path in paths:
        with open(path, encoding="utf-8") as todo_file:
            text = scope_todo_text(path=path, text=todo_file.read())
        entries.extend(parse_entries(path=path, text=text))
        done_by_path[path] = count_committed_done(path=path, text=text)
        unlabeled.extend(find_unlabeled_entries(path=path, text=text))
    context = build_context(
        entries=entries,
        done_by_path=done_by_path,
        unlabeled=unlabeled,
        base_dir=base_dir,
    )
    if context is None:
        return
    output = {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": context}}
    print(json.dumps(output))


if __name__ == "__main__":
    main()
