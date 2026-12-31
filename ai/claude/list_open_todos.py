#!/usr/bin/env python3
"""
List a repo's open todos, grouped by the objectives they serve.

Backs the `todo` shorthand. Todos read through the session-start hook's parser
(`inject_open_todos.py`), so both agree on what counts as an open entry.

Objectives come from `todo_objectives.md` at the root of the repo holding the
todo files, one `- slug: Name` bullet each, most important first. An entry joins
an objective with an indented `O: slug` line among its labels. A repo with no
objectives file gets one flat list.

Usage:
    list_open_todos.py [--all] [<directory>]

    --all also lists the entries with no objective that sit below P2.

Example:
    list_open_todos.py ~/Projects/foo
"""

import argparse
import importlib.util
import os
import re
import sys
from collections.abc import Iterable
from dataclasses import dataclass
from types import ModuleType

HOOK_PATH = os.path.join(
    os.path.dirname(os.path.realpath(__file__)),
    "../files/Users/user/.claude/hooks/inject_open_todos.py",
)
OBJECTIVES_NAME = "todo_objectives.md"

# Let only urgent entries jump ahead of the objectives.
URGENT_PRIORITY = 1

# Show an entry with no objective once it's due soon, so it gets one or gets demoted.
UNASSIGNED_PRIORITY = 2

# Fit a row on one line of a wide terminal.
HEAD_CHARS = 80

# Mark the top row as the one to pick up first.
PICK_MARKER = "\N{HEAVY RIGHT-POINTING ANGLE QUOTATION MARK ORNAMENT}"

OBJECTIVE_PATTERN = re.compile(r"^- ([a-z0-9-]+): (.+)$")
OBJECTIVE_LABEL_PATTERN = re.compile(r"^\s+O: (\S+)\s*$")


@dataclass
class Todo:
    """One open todo, with the objective its entry names."""

    head: str
    priority: int
    severity: int
    project: str
    objective: str


@dataclass
class Group:
    """One titled run of rows."""

    title: str
    todos: list[Todo]


def load_hook() -> ModuleType:
    """Loads the session-start hook, whose parser decides what counts as an open todo."""
    spec = importlib.util.spec_from_file_location("inject_open_todos", HOOK_PATH)
    if spec is None or spec.loader is None:
        raise ImportError(f'could not load "{HOOK_PATH}"')
    module = importlib.util.module_from_spec(spec)

    # Register the module before running it: its dataclasses look themselves up by name.
    sys.modules["inject_open_todos"] = module
    spec.loader.exec_module(module)
    return module


HOOK = load_hook()


def parse_objectives(text: str) -> dict[str, str]:
    """
    Parses the objectives file.

    :param text: The file's contents.
    :return: Slug to name, in the file's order, which is the ranking.
    """
    name_by_slug: dict[str, str] = {}
    for line in text.splitlines():
        match = OBJECTIVE_PATTERN.match(line)
        if match is None:
            continue
        name_by_slug[match.group(1)] = match.group(2).strip()
    return name_by_slug


def find_objective(
    lines: list[str],
    head_line: int,
) -> str:
    """
    Finds the objective an entry names.

    :param lines: The todo file's lines.
    :param head_line: The entry's 1-based head line.
    :return: The slug, or an empty string when the entry names none.
    """
    for line in lines[head_line:]:
        match = OBJECTIVE_LABEL_PATTERN.match(line)
        if match is not None:
            return match.group(1)
        elif line and not line[0].isspace():
            return ""
    return ""


def name_project(
    path: str,
    root: str,
) -> str:
    """
    Names the project a todo file belongs to.

    :param path: The todo file.
    :param root: The repo root holding it.
    :return: The file's folder name without a `_todo` suffix (e.g. "foo" for
        "foo_todo/todo.md"), or "root" for a file at the repo root.
    """
    folder = os.path.dirname(os.path.realpath(path))
    if folder == os.path.realpath(root):
        return "root"
    return os.path.basename(folder).removesuffix("_todo")


def resolve_files(
    cwd: str,
    map_path: str,
) -> list[str]:
    """
    Finds the todo files to list for a directory.

    A repo the personal todo map lists reads only its workspace. The repo hosting
    those workspaces reads them too, unlike at session start, since a list of
    everything open there would otherwise skip them.

    :param cwd: Directory inside the repo.
    :param map_path: The personal todo map.
    :return: Paths of the todo files.
    """
    workspace_by_repo = HOOK.read_map(map_path=map_path)
    _, paths = HOOK.resolve_todo_files(cwd=cwd, workspace_by_repo=workspace_by_repo)
    for path in paths:
        if os.path.realpath(path) in workspace_by_repo.values():
            return paths
    _, paths = HOOK.resolve_todo_files(cwd=cwd, workspace_by_repo={})
    return paths


def read_todos(
    paths: Iterable[str],
    root: str,
) -> tuple[list[Todo], int]:
    """
    Reads the open todos, sorted by priority, then severity, then file order.

    :param paths: Todo files to read.
    :param root: The repo root holding them.
    :return: The labeled todos, then how many open checkboxes carry no priority.
    """
    todos: list[Todo] = []
    unlabeled_count = 0
    for path in paths:
        with open(path, encoding="utf-8") as todo_file:
            text = HOOK.scope_todo_text(path=path, text=todo_file.read())
        lines = text.splitlines()
        for entry in HOOK.parse_open_entries(path=path, text=text):
            if entry.priority == HOOK.UNLABELED:
                if entry.has_checkbox:
                    unlabeled_count += 1
                continue
            todos.append(
                Todo(
                    head=entry.head,
                    priority=entry.priority,
                    severity=entry.severity,
                    project=name_project(path=path, root=root),
                    objective=find_objective(lines=lines, head_line=entry.line),
                )
            )
    todos.sort(key=lambda todo: (todo.priority, todo.severity))
    return todos, unlabeled_count


def group_todos(
    todos: Iterable[Todo],
    name_by_slug: dict[str, str],
    show_all: bool,
) -> list[Group]:
    """
    Sorts todos into the groups to show, in display order.

    :param todos: Every open todo, already sorted.
    :param name_by_slug: Ranked objectives, from `parse_objectives`; an empty
        mapping puts everything in one group.
    :param show_all: True shows every entry with no objective, not only those due soon.
    :return: Urgent entries, each objective's entries, then those with none.
    """
    if not name_by_slug:
        return [Group(title="Open todos", todos=list(todos))]
    urgent = Group(title="Urgent", todos=[])
    unassigned = Group(title="No objective", todos=[])
    group_by_slug: dict[str, Group] = {}
    for slug, name in name_by_slug.items():
        group_by_slug[slug] = Group(title=name, todos=[])
    hidden_count = 0
    for todo in todos:
        if todo.priority <= URGENT_PRIORITY:
            urgent.todos.append(todo)
        elif todo.objective in group_by_slug:
            group_by_slug[todo.objective].todos.append(todo)
        elif todo.priority <= UNASSIGNED_PRIORITY:
            unassigned.todos.append(todo)
        elif show_all:
            unassigned.todos.append(todo)
        else:
            hidden_count += 1
    if hidden_count > 0:
        unassigned.title += f" (+{hidden_count:,} below P{UNASSIGNED_PRIORITY}; --all lists them)"
    return [urgent, *group_by_slug.values(), unassigned]


def render(groups: Iterable[Group]) -> str:
    """
    Renders the groups as numbered rows.

    Rows number straight through every group, so one number names one row. The
    first row carries the recommended-pick marker.

    :param groups: Groups in display order. Empty ones are left out, except a
        titled note on hidden entries.
    :return: The list as text.
    """
    lines: list[str] = []
    number = 0
    for group in groups:
        if not group.todos and "--all" not in group.title:
            continue
        lines.append("")
        lines.append(group.title)
        for todo in group.todos:
            number += 1
            marker = PICK_MARKER if number == 1 else " "
            severity = "  " if todo.severity == HOOK.UNLABELED else f"S{todo.severity}"
            head = todo.head
            if len(head) > HEAD_CHARS:
                head = head[:HEAD_CHARS].rsplit(" ", 1)[0] + "..."
            lines.append(f"{marker} {number:>3}. P{todo.priority} {severity}  {todo.project:<22}  {head}")
    return "\n".join(lines).strip("\n")


def main() -> None:
    """Prints the open todos for the repo holding the given directory."""
    parser = argparse.ArgumentParser(description="List a repo's open todos by objective.")
    parser.add_argument("directory", nargs="?", default=os.getcwd())
    parser.add_argument("--all", action="store_true", dest="show_all")
    arguments = parser.parse_args()
    contexts_dir = os.environ.get("CLAUDE_CONTEXTS_DIR", os.path.expanduser("~/.dot-star/ai/contexts"))
    paths = resolve_files(cwd=arguments.directory, map_path=os.path.join(contexts_dir, HOOK.MAP_NAME))
    if not paths:
        print("No todo files here.")
        return
    root = HOOK.git_output(cwd=os.path.dirname(os.path.realpath(paths[0])), args=["rev-parse", "--show-toplevel"])
    objectives_path = os.path.join(root, OBJECTIVES_NAME)
    name_by_slug: dict[str, str] = {}
    if os.path.isfile(objectives_path):
        with open(objectives_path, encoding="utf-8") as objectives_file:
            name_by_slug = parse_objectives(text=objectives_file.read())
    todos, unlabeled_count = read_todos(paths=paths, root=root)
    print(render(groups=group_todos(todos=todos, name_by_slug=name_by_slug, show_all=arguments.show_all)))
    if unlabeled_count > 0:
        print(f"\n{unlabeled_count:,} more open with no priority label")

    # Name a slug the objectives file lacks, so a typo can't quietly drop an entry from its group.
    if name_by_slug:
        for todo in todos:
            if todo.objective and todo.objective not in name_by_slug:
                print(f'Unknown objective "{todo.objective}" on: {todo.head[:HEAD_CHARS]}')


if __name__ == "__main__":
    main()
