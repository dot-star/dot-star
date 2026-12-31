#!/usr/bin/env python3
"""
List a repo's open todos: goals in order, then what's left in each area.

Backs the `todo` shorthand. Todos read through the session-start hook's parser
(`inject_open_todos.py`), so both agree on what counts as an open entry.

Goals and areas come from `todo_objectives.md` at the root of the repo holding
the todo files, as `- slug: Name` bullets under a `## Goals` and a `## Areas`
heading, goals most important first. A goal can carry a `Done when:` sub-bullet;
an area carries one `Default for:` sub-bullet per todo file it owns.

An entry joins a goal with an indented `G: slug` line among its labels. Every
entry belongs to an area: the one its `A: slug` line names, else the one owning
its file. A repo with no objectives file gets one flat list.

Usage:
    list_open_todos.py [--all] [<directory>]

    --all lists every entry left in the areas, not only the first few of each.

Example:
    list_open_todos.py ~/Projects/foo
"""

import argparse
import importlib.util
import os
import re
import sys
from collections.abc import Iterable
from collections.abc import Mapping
from dataclasses import dataclass
from types import ModuleType

HOOK_PATH = os.path.join(
    os.path.dirname(os.path.realpath(__file__)),
    "../files/Users/user/.claude/hooks/inject_open_todos.py",
)
OBJECTIVES_NAME = "todo_objectives.md"

# Let only urgent entries jump ahead of the goals.
URGENT_PRIORITY = 1

# Show an entry outside every goal once it's due soon, so a count never hides it.
DUE_SOON_PRIORITY = 2

# Show enough of each area to pick from without letting a long one crowd out the rest.
AREA_ROWS = 10

# Fit a row on one line of a wide terminal.
HEAD_CHARS = 80

# Mark the top row as the one to pick up first.
PICK_MARKER = "\N{HEAVY RIGHT-POINTING ANGLE QUOTATION MARK ORNAMENT}"

SECTION_PATTERN = re.compile(r"^## (.+?)\s*$")
OBJECTIVE_PATTERN = re.compile(r"^- ([a-z0-9-]+): (.+)$")
DETAIL_PATTERN = re.compile(r"^\s+- (Done when|Default for): (.+)$")
OBJECTIVE_LABEL_PATTERN = re.compile(r"^\s+([AG]): (\S+)\s*$")


@dataclass
class Objective:
    """One goal or area from the objectives file."""

    name: str
    done_when: str
    files: list[str]


@dataclass
class Objectives:
    """The objectives file: slug to objective per section, in file order."""

    goals: dict[str, Objective]
    areas: dict[str, Objective]


@dataclass
class Todo:
    """One open todo, with the goal and area it belongs to; either can be empty."""

    head: str
    priority: int
    severity: int
    project: str
    goal: str
    area: str


@dataclass
class Group:
    """One titled run of rows, and how many more it leaves out."""

    title: str
    todos: list[Todo]
    hidden_count: int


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


def parse_objectives(text: str) -> Objectives:
    """
    Parses the objectives file.

    :param text: The file's contents.
    :return: The goals and areas, each in the file's order.
    """
    objectives = Objectives(goals={}, areas={})
    section: dict[str, Objective] | None = None
    objective: Objective | None = None
    for line in text.splitlines():
        section_match = SECTION_PATTERN.match(line)
        objective_match = OBJECTIVE_PATTERN.match(line)
        detail_match = DETAIL_PATTERN.match(line)
        if section_match is not None:
            section = {"Goals": objectives.goals, "Areas": objectives.areas}.get(section_match.group(1))
            objective = None
        elif section is None:
            continue
        elif objective_match is not None:
            objective = Objective(name=objective_match.group(2).strip(), done_when="", files=[])
            section[objective_match.group(1)] = objective
        elif detail_match is None:
            continue
        elif objective is None:
            continue
        elif detail_match.group(1) == "Done when":
            objective.done_when = detail_match.group(2).strip()
        else:
            objective.files.append(detail_match.group(2).strip())
    return objectives


def find_objective_labels(
    lines: list[str],
    head_line: int,
) -> dict[str, str]:
    """
    Finds the goal and area an entry names.

    :param lines: The todo file's lines.
    :param head_line: The entry's 1-based head line.
    :return: Slug by label letter (e.g. {"G": "launch"}), without the letters it lacks.
    """
    slug_by_letter: dict[str, str] = {}
    for line in lines[head_line:]:
        match = OBJECTIVE_LABEL_PATTERN.match(line)
        if match is not None:
            slug_by_letter[match.group(1)] = match.group(2)
        elif line and not line[0].isspace():
            break
    return slug_by_letter


def find_default_area(
    path: str,
    root: str,
    areas: Mapping[str, Objective],
) -> str:
    """
    Finds the area that owns a todo file.

    :param path: The todo file.
    :param root: The repo root holding it.
    :param areas: Areas by slug, from `parse_objectives`.
    :return: The slug, or an empty string when no area lists the file.
    """
    relative_path = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    for slug, area in areas.items():
        if relative_path in area.files:
            return slug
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
    areas: Mapping[str, Objective],
) -> tuple[list[Todo], int]:
    """
    Reads the open todos, sorted by priority, then severity, then file order.

    :param paths: Todo files to read.
    :param root: The repo root holding them.
    :param areas: Areas by slug, from `parse_objectives`.
    :return: The labeled todos, then how many open checkboxes carry no priority.
    """
    todos: list[Todo] = []
    unlabeled_count = 0
    for path in paths:
        with open(path, encoding="utf-8") as todo_file:
            text = HOOK.scope_todo_text(path=path, text=todo_file.read())
        lines = text.splitlines()
        default_area = find_default_area(path=path, root=root, areas=areas)
        for entry in HOOK.parse_open_entries(path=path, text=text):
            if entry.priority == HOOK.UNLABELED:
                if entry.has_checkbox:
                    unlabeled_count += 1
                continue
            slug_by_letter = find_objective_labels(lines=lines, head_line=entry.line)
            todos.append(
                Todo(
                    head=entry.head,
                    priority=entry.priority,
                    severity=entry.severity,
                    project=name_project(path=path, root=root),
                    goal=slug_by_letter.get("G", ""),
                    area=slug_by_letter.get("A", default_area),
                )
            )
    todos.sort(key=lambda todo: (todo.priority, todo.severity))
    return todos, unlabeled_count


def group_goals(
    todos: Iterable[Todo],
    goals: Mapping[str, Objective],
) -> tuple[list[Group], list[Todo]]:
    """
    Pulls out the todos listed ahead of the areas.

    :param todos: Every open todo, already sorted.
    :param goals: Ranked goals by slug, from `parse_objectives`.
    :return: The urgent group, then one per goal; and the todos in neither.
    """
    urgent = Group(title="Urgent", todos=[], hidden_count=0)
    group_by_slug: dict[str, Group] = {}
    for slug, goal in goals.items():
        title = goal.name
        if goal.done_when:
            title += f" (done when {goal.done_when})"
        group_by_slug[slug] = Group(title=title, todos=[], hidden_count=0)
    rest: list[Todo] = []
    for todo in todos:
        if todo.priority <= URGENT_PRIORITY:
            urgent.todos.append(todo)
        elif todo.goal in group_by_slug:
            group_by_slug[todo.goal].todos.append(todo)
        else:
            rest.append(todo)
    return [urgent, *group_by_slug.values()], rest


def group_areas(
    todos: Iterable[Todo],
    areas: Mapping[str, Objective],
    show_all: bool,
) -> list[Group]:
    """
    Sorts the todos outside every goal into areas, each title counting all it holds.

    :param todos: Todos no goal lists, already sorted.
    :param areas: Areas by slug, from `parse_objectives`.
    :param show_all: True shows every todo; False shows each area's first
        `AREA_ROWS`, plus any others due soon.
    :return: One group per area holding any, then those with no known area.
    """
    members_by_slug: dict[str, list[Todo]] = {}
    for slug in areas:
        members_by_slug[slug] = []
    unfiled: list[Todo] = []
    for todo in todos:
        members_by_slug.get(todo.area, unfiled).append(todo)
    named_members: list[tuple[str, list[Todo]]] = []
    for slug, members in members_by_slug.items():
        named_members.append((areas[slug].name, members))
    named_members.append(("No area", unfiled))
    groups: list[Group] = []
    for name, members in named_members:
        if not members:
            continue
        shown: list[Todo] = []
        for todo in members:
            if show_all:
                shown.append(todo)
            elif len(shown) < AREA_ROWS:
                shown.append(todo)
            elif todo.priority <= DUE_SOON_PRIORITY:
                shown.append(todo)
        groups.append(
            Group(
                title=f"{name} ({len(members):,})",
                todos=shown,
                hidden_count=len(members) - len(shown),
            )
        )
    return groups


def render_row(
    todo: Todo,
    number: int,
) -> str:
    """
    Renders one todo; the first row carries the recommended-pick marker.

    :param todo: The todo.
    :param number: Its row number.
    :return: The row.
    """
    marker = PICK_MARKER if number == 1 else " "
    severity = "  " if todo.severity == HOOK.UNLABELED else f"S{todo.severity}"
    head = todo.head
    if len(head) > HEAD_CHARS:
        head = head[:HEAD_CHARS].rsplit(" ", 1)[0] + "..."
    return f"{marker} {number:>3}. P{todo.priority} {severity}  {todo.project:<22}  {head}"


def render(
    groups: Iterable[Group],
    areas: Iterable[Group],
) -> str:
    """
    Renders the groups as numbered rows, then the areas beneath one heading.

    Rows number straight through, so one number names one row.

    :param groups: Groups in display order. Empty ones are left out.
    :param areas: Area groups; one that leaves rows out ends on how many.
    :return: The list as text.
    """
    lines: list[str] = []
    number = 0
    for group in groups:
        if not group.todos:
            continue
        lines.extend(["", group.title])
        for todo in group.todos:
            number += 1
            lines.append(render_row(todo=todo, number=number))
    area_lines: list[str] = []
    for area in areas:
        if area_lines:
            area_lines.append("")
        area_lines.append(f"  {area.title}")
        for todo in area.todos:
            number += 1
            area_lines.append(render_row(todo=todo, number=number))
        if area.hidden_count > 0:
            area_lines.append(f"       ({area.hidden_count:,} more)")
    if area_lines:
        lines.extend(["", "Areas: what's left outside the goals (--all lists every todo)", *area_lines])
    return "\n".join(lines).strip("\n")


def find_unknown_slugs(
    todos: Iterable[Todo],
    objectives: Objectives,
) -> list[str]:
    """
    Finds labels naming a slug the objectives file lacks, so a typo can't quietly misfile an entry.

    :param todos: Every open todo.
    :param objectives: The parsed objectives file.
    :return: One warning per bad label.
    """
    warnings: list[str] = []
    for todo in todos:
        head = todo.head[:HEAD_CHARS]
        if todo.goal and todo.goal not in objectives.goals:
            warnings.append(f'Unknown goal "{todo.goal}" on: {head}')
        if todo.area and todo.area not in objectives.areas:
            warnings.append(f'Unknown area "{todo.area}" on: {head}')
    return warnings


def main() -> None:
    """Prints the open todos for the repo holding the given directory."""
    parser = argparse.ArgumentParser(description="List a repo's open todos by goal, then area.")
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
    objectives: Objectives | None = None
    areas: dict[str, Objective] = {}
    if os.path.isfile(objectives_path):
        with open(objectives_path, encoding="utf-8") as objectives_file:
            objectives = parse_objectives(text=objectives_file.read())
        areas = objectives.areas
    todos, unlabeled_count = read_todos(paths=paths, root=root, areas=areas)
    warnings: list[str] = []
    if objectives is None:
        print(render(groups=[Group(title="Open todos", todos=todos, hidden_count=0)], areas=[]))
    else:
        goal_groups, rest = group_goals(todos=todos, goals=objectives.goals)
        area_groups = group_areas(todos=rest, areas=areas, show_all=arguments.show_all)
        print(render(groups=goal_groups, areas=area_groups))
        warnings = find_unknown_slugs(todos=todos, objectives=objectives)
    if unlabeled_count > 0:
        print(f"\n{unlabeled_count:,} more open with no priority label")
    for warning in warnings:
        print(warning)


if __name__ == "__main__":
    main()
