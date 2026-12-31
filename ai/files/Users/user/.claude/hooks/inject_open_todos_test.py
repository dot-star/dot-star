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
from inject_open_todos import count_committed_done
from inject_open_todos import done_heads
from inject_open_todos import find_unlabeled_entries
from inject_open_todos import parse_entries
from inject_open_todos import read_map
from inject_open_todos import resolve_todo_files
from inject_open_todos import scope_todo_text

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

CLAUDE_TEXT = """# Foo

- Bar the baz
  P1

## TODO

- [ ] Fix the qux
  P2
  S3

### Notes

- [ ] Fix the nested note
  P2

## Usage

- [ ] Run the example
  P1
"""

FENCED_TEXT = """# Todo

```
- [ ] Show the format
  P1
```
- [ ] Fix the real one
  P2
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


def commit_all(repo: str) -> None:
    """
    Commits everything staged in the repo under a throwaway identity.

    :param repo: The repo to commit in.
    """
    subprocess.run(
        [
            "git",
            "-C",
            repo,
            "-c",
            "user.name=Foo",
            "-c",
            "user.email=foo@example.com",
            "commit",
            "--quiet",
            "-m",
            "Foo",
        ],
        check=True,
    )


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


class ScopeTodoTextTest(unittest.TestCase):
    """Test the `scope_todo_text` function."""

    def test_keeps_only_todo_section_outside_todo_md(self) -> None:
        """Ensure scope_todo_text keeps a CLAUDE.md's TODO section and its subsections only."""
        scoped = scope_todo_text(path="CLAUDE.md", text=CLAUDE_TEXT)
        heads = [entry.head for entry in parse_entries(path="CLAUDE.md", text=scoped)]
        self.assertEqual(heads, ["Fix the qux", "Fix the nested note"])

    def test_keeps_line_numbers(self) -> None:
        """Ensure scope_todo_text blanks lines rather than dropping them."""
        scoped = scope_todo_text(path="CLAUDE.md", text=CLAUDE_TEXT)
        self.assertEqual(parse_entries(path="CLAUDE.md", text=scoped)[0].line, 8)

    def test_skips_fenced_example(self) -> None:
        """Ensure scope_todo_text blanks a fenced entry even in a todo.md."""
        scoped = scope_todo_text(path="todo.md", text=FENCED_TEXT)
        heads = [entry.head for entry in parse_entries(path="todo.md", text=scoped)]
        self.assertEqual(heads, ["Fix the real one"])

    def test_keeps_whole_todo_md(self) -> None:
        """Ensure scope_todo_text leaves a todo.md without fences unchanged."""
        self.assertEqual(scope_todo_text(path="todo.md", text=TODO_TEXT), TODO_TEXT.rstrip("\n"))


class BuildContextTest(unittest.TestCase):
    """Test the `build_context` function."""

    def test_returns_none_without_due_entries(self) -> None:
        """Ensure build_context stays silent when nothing is P2 or better."""
        entries = parse_entries(path="todo.md", text="- [ ] Foo\n  P3\n  S2\n")
        self.assertIsNone(build_context(entries=entries, done_by_path={}, unlabeled=[], base_dir="."))

    def test_orders_by_priority_then_severity(self) -> None:
        """Ensure build_context lists P1 first and breaks a P tie by S."""
        text = "- [ ] Bar\n  P2\n  S3\n- [ ] Baz\n  P2\n  S1\n- [ ] Foo\n  P1\n  S4\n"
        context = build_context(
            entries=parse_entries(path="todo.md", text=text), done_by_path={}, unlabeled=[], base_dir="."
        )
        assert context is not None
        picks = [line.split(": ", 1)[1].split(" (")[0] for line in context.splitlines() if line.startswith("- ")]
        self.assertEqual(picks, ["Foo", "Baz", "Bar"])

    def test_counts_every_due_entry(self) -> None:
        """Ensure build_context counts due entries beyond the ones it shows."""
        text = "".join(f"- [ ] Foo {number}\n  P2\n  S3\n" for number in range(5))
        context = build_context(
            entries=parse_entries(path="todo.md", text=text), done_by_path={}, unlabeled=[], base_dir="."
        )
        assert context is not None
        self.assertIn("5 open todos at P2 or better", context)

    def test_offers_sweep_without_due_entries(self) -> None:
        """Ensure build_context offers the sweep when committed done entries wait but nothing is due."""
        entries = parse_entries(path="todo.md", text="- [ ] Foo\n  P3\n  S2\n")
        context = build_context(
            entries=entries, done_by_path={"todo.md": 2, "bar/todo.md": 0}, unlabeled=[], base_dir="."
        )
        assert context is not None
        self.assertIn("2 checked-off todos already committed (todo.md: 2)", context)
        self.assertIn("reply **`[s]weep`**", context)
        self.assertNotIn("📋", context)

    def test_offers_labeling_without_due_entries(self) -> None:
        """Ensure build_context offers labeling when an entry lacks a label but nothing is due."""
        unlabeled = find_unlabeled_entries(path="todo.md", text="- [ ] Foo\n")
        context = build_context(entries=[], done_by_path={}, unlabeled=unlabeled, base_dir=".")
        assert context is not None
        self.assertIn("(todo.md:1)", context)
        self.assertIn("🏷️ 1 todo missing a label; reply **`[la]bel`**", context)
        self.assertNotIn("📋", context)


class FindUnlabeledEntriesTest(unittest.TestCase):
    """Test the `find_unlabeled_entries` function."""

    def find_heads(
        self,
        path: str,
        text: str,
    ) -> list[str]:
        """
        Returns the heads find_unlabeled_entries reports.

        :param path: Path to hand it.
        :param text: File contents to hand it.
        :return: Each reported entry's head.
        """
        heads: list[str] = []
        for entry in find_unlabeled_entries(path=path, text=text):
            heads.append(entry.head)
        return heads

    def test_finds_entry_without_labels(self) -> None:
        """Ensure find_unlabeled_entries skips labeled, done and plain-bullet entries."""
        text = TODO_TEXT + "- Foo without a checkbox\n"
        self.assertEqual(self.find_heads(path="todo.md", text=text), ["Check the trailing period"])

    def test_finds_entry_missing_one_label(self) -> None:
        """Ensure find_unlabeled_entries reports an entry carrying only one of the two labels."""
        text = "- [ ] Foo\n  P2\n- [ ] Bar\n  S3\n- [ ] Baz\n  P2\n  S3\n"
        self.assertEqual(self.find_heads(path="todo.md", text=text), ["Foo", "Bar"])

    def test_reads_labels_past_a_blank_line(self) -> None:
        """Ensure find_unlabeled_entries accepts labels below detail set off by blank lines."""
        text = "- [ ] Foo\n\n  - Detail\n\n  P2\n  S3\n"
        self.assertEqual(self.find_heads(path="todo.md", text=text), [])

    def test_skips_fenced_example(self) -> None:
        """Ensure find_unlabeled_entries skips an entry inside a code fence."""
        self.assertEqual(self.find_heads(path="todo.md", text="```\n- [ ] Foo\n```\n"), [])

    def test_skips_other_markdown(self) -> None:
        """Ensure find_unlabeled_entries leaves a CLAUDE.md checklist alone."""
        self.assertEqual(self.find_heads(path="CLAUDE.md", text="## TODO\n\n- [ ] Foo\n"), [])


class DoneHeadsTest(unittest.TestCase):
    """Test the `done_heads` function."""

    def test_collects_checked_off_heads(self) -> None:
        """Ensure done_heads keeps only the checked-off bullets."""
        self.assertEqual(done_heads(text=TODO_TEXT), {"Drop the old cache"})


class CountCommittedDoneTest(unittest.TestCase):
    """Test the `count_committed_done` function."""

    def test_skips_uncommitted_check_off(self) -> None:
        """Ensure count_committed_done counts a box ticked at HEAD but not one ticked only on disk."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": TODO_TEXT})
            commit_all(repo=repo)
            text = TODO_TEXT.replace("- [ ] Add a dark theme", "- [x] Add a dark theme")
            count = count_committed_done(path=os.path.join(repo, "todo.md"), text=text)
            self.assertEqual(count, 1)

    def test_counts_nothing_without_a_commit(self) -> None:
        """Ensure count_committed_done returns 0 when the repo has no HEAD yet."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": TODO_TEXT})
            self.assertEqual(count_committed_done(path=os.path.join(repo, "todo.md"), text=TODO_TEXT), 0)


class ResolveTodoFilesTest(unittest.TestCase):
    """Test the `resolve_todo_files` function."""

    def test_skips_other_repos_workspaces(self) -> None:
        """Ensure resolve_todo_files drops a tracked todo file the map assigns to another repo."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": "", "foo_todo/todo.md": ""})
            workspace_by_repo = {"/elsewhere": os.path.join(repo, "foo_todo", "todo.md")}
            _, paths = resolve_todo_files(cwd=repo, workspace_by_repo=workspace_by_repo)
            self.assertEqual(paths, [os.path.join(repo, "todo.md")])

    def test_lists_sectioned_docs(self) -> None:
        """Ensure resolve_todo_files lists tracked CLAUDE.md and README.md beside todo.md."""
        with tempfile.TemporaryDirectory() as directory:
            files = {"todo.md": "", "foo/CLAUDE.md": "", "README.md": "", "bar.md": ""}
            repo = make_repo(directory=directory, files=files)
            _, paths = resolve_todo_files(cwd=repo, workspace_by_repo={})
            expected = [os.path.join(repo, name) for name in ("README.md", "foo/CLAUDE.md", "todo.md")]
            self.assertEqual(sorted(paths), expected)

    def test_skips_dangling_symlink(self) -> None:
        """Ensure resolve_todo_files skips a tracked CLAUDE.md whose symlink target is missing."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"todo.md": ""})
            os.symlink("missing/CLAUDE.md", os.path.join(repo, "CLAUDE.md"))
            subprocess.run(["git", "-C", repo, "add", "--", "CLAUDE.md"], check=True)
            _, paths = resolve_todo_files(cwd=repo, workspace_by_repo={})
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
            self.assertIn("1 open todo missing a `P#` or `S#` line (todo.md:13)", context)

    def test_reads_todo_section_of_claude_md(self) -> None:
        """Ensure the hook reports a CLAUDE.md TODO entry at its real line."""
        with tempfile.TemporaryDirectory() as directory:
            repo = make_repo(directory=directory, files={"CLAUDE.md": CLAUDE_TEXT})
            output = run_hook(payload={"source": "startup", "cwd": repo}, contexts_dir=directory)
            context = json.loads(output)["hookSpecificOutput"]["additionalContext"]
            self.assertIn("2 open todos at P2 or better", context)
            self.assertIn("- P2 S3: Fix the qux (CLAUDE.md:8)", context)


if __name__ == "__main__":
    unittest.main()
