#!/usr/bin/env python3
"""
Tests for inject_open_todos: which todo entries a fresh session hears about.

    Usage:
        python ai/files/Users/user/.claude/hooks/inject_open_todos_test.py
"""

import json
import os
import subprocess
import tempfile
import unittest

from inject_open_todos import build_context
from inject_open_todos import parse_entries
from inject_open_todos import read_map
from inject_open_todos import resolve_todo_files

HOOKS_DIR = os.path.dirname(os.path.abspath(__file__))
HOOK_PATH = os.path.join(HOOKS_DIR, "inject_open_todos.py")

TODO_TEXT = """# Todo

- [ ] Fix the login redirect
  Detail line.
  P2
  S1
- [ ] Add a dark theme
  P3
  S5
- [x] Drop the old cache
  P1
  S3
- [ ] Check the trailing period
- Rename the deploy script
  P1
  S4

## Notes

  P1
"""


def make_repo(
    directory: str,
    files: dict[str, str],
) -> str:
    """
    Creates a git repo holding the given files, all tracked.

    :param directory: Parent directory to create the repo in.
    :param files: Relative path to contents for each file.
    :return: The repo's real path.
    """
    repo = os.path.realpath(os.path.join(directory, "repo"))
    os.makedirs(repo)
    subprocess.run(["git", "init", "--quiet", repo], check=True)
    for relative, text in files.items():
        path = os.path.join(repo, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
    subprocess.run(["git", "-C", repo, "add", "--", *files], check=True)
    return repo


def run_hook(
    payload: dict[str, str],
    contexts_dir: str,
) -> str:
    """
    Runs the hook as Claude Code would and returns its stdout.

    :param payload: The SessionStart payload to send on stdin.
    :param contexts_dir: Directory to read the todo map from.
    :return: Whatever the hook printed.
    """
    result = subprocess.run(
        [HOOK_PATH],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        check=True,
        env={**os.environ, "CLAUDE_CONTEXTS_DIR": contexts_dir},
    )
    return result.stdout


class ParseEntriesTest(unittest.TestCase):
    """Test the `parse_entries` function."""

    def test_keeps_open_labeled_entries(self) -> None:
        """Ensure parse_entries keeps labeled entries with or without a checkbox."""
        heads = [entry.head for entry in parse_entries(path="todo.md", text=TODO_TEXT)]
        self.assertEqual(heads, ["Fix the login redirect", "Add a dark theme", "Rename the deploy script"])

    def test_reads_both_labels(self) -> None:
        """Ensure parse_entries reads priority and severity off the label lines."""
        entry = parse_entries(path="todo.md", text=TODO_TEXT)[0]
        self.assertEqual((entry.priority, entry.severity, entry.line), (2, 1, 3))

    def test_ignores_label_after_section_heading(self) -> None:
        """Ensure parse_entries ends an entry at a heading so a stray label attaches to nothing."""
        entries = parse_entries(path="todo.md", text="- [ ] Foo\n\n## Bar\n\n  P1\n")
        self.assertEqual(entries, [])


class BuildContextTest(unittest.TestCase):
    """Test the `build_context` function."""

    def test_returns_none_without_due_entries(self) -> None:
        """Ensure build_context stays silent when nothing is P2 or better."""
        entries = parse_entries(path="todo.md", text="- [ ] Foo\n  P3\n  S2\n")
        self.assertIsNone(build_context(entries=entries, base_dir="."))

    def test_orders_by_priority_then_severity(self) -> None:
        """Ensure build_context lists P1 first and breaks a P tie by S."""
        text = "- [ ] Bar\n  P2\n  S3\n- [ ] Baz\n  P2\n  S1\n- [ ] Foo\n  P1\n  S4\n"
        context = build_context(entries=parse_entries(path="todo.md", text=text), base_dir=".")
        assert context is not None
        picks = [line.split(": ", 1)[1].split(" (")[0] for line in context.splitlines() if line.startswith("- ")]
        self.assertEqual(picks, ["Foo", "Baz", "Bar"])

    def test_counts_every_due_entry(self) -> None:
        """Ensure build_context counts due entries beyond the ones it shows."""
        text = "".join(f"- [ ] Foo {number}\n  P2\n  S3\n" for number in range(5))
        context = build_context(entries=parse_entries(path="todo.md", text=text), base_dir=".")
        assert context is not None
        self.assertIn("5 open todos at P2 or better", context)


class ResolveTodoFilesTest(unittest.TestCase):
    """Test the `resolve_todo_files` function."""

    def test_skips_other_repos_workspaces(self) -> None:
        """Ensure resolve_todo_files drops a tracked todo file the map assigns to another repo."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": "", "foo_todo/todo.md": ""})
            workspace_by_repo = {"/elsewhere": os.path.join(repo, "foo_todo", "todo.md")}
            _, paths = resolve_todo_files(cwd=repo, workspace_by_repo=workspace_by_repo)
            self.assertEqual(paths, [os.path.join(repo, "todo.md")])

    def test_reads_mapped_workspace(self) -> None:
        """Ensure resolve_todo_files reads only the mapped workspace for a mapped repo."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": ""})
            workspace = os.path.join(directory, "workspace.md")
            with open(workspace, "w", encoding="utf-8") as handle:
                handle.write("")
            _, paths = resolve_todo_files(cwd=repo, workspace_by_repo={repo: os.path.realpath(workspace)})
            self.assertEqual(paths, [os.path.realpath(workspace)])


class ReadMapTest(unittest.TestCase):
    """Test the `read_map` function."""

    def test_reads_backticked_rows(self) -> None:
        """Ensure read_map pairs each row's first and last backticked paths."""
        with tempfile.TemporaryDirectory() as directory:
            map_path = os.path.join(directory, "map.md")
            with open(map_path, "w", encoding="utf-8") as handle:
                handle.write("| Repo | File |\n|---|---|\n| `/foo` (public) | `/bar/todo.md` |\n")
            self.assertEqual(read_map(map_path=map_path), {"/foo": "/bar/todo.md"})


class MainTest(unittest.TestCase):
    """Test the hook end to end."""

    def test_stays_silent_on_resume(self) -> None:
        """Ensure the hook prints nothing when a session resumes."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": TODO_TEXT})
            self.assertEqual(run_hook(payload={"source": "resume", "cwd": repo}, contexts_dir=directory), "")

    def test_injects_note_on_startup(self) -> None:
        """Ensure the hook injects the due count and top pick on a fresh start."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": TODO_TEXT})
            output = run_hook(payload={"source": "startup", "cwd": repo}, contexts_dir=directory)
            context = json.loads(output)["hookSpecificOutput"]["additionalContext"]
            self.assertIn("2 open todos at P2 or better", context)
            self.assertIn("- P1 S4: Rename the deploy script (todo.md:14)", context)


if __name__ == "__main__":
    unittest.main()
