#!/usr/bin/env python3
"""
Tests for list_open_todos: which group each open todo lands in.

    Usage:
        python ai/claude/list_open_todos_test.py
"""

import os
import subprocess
import sys
import tempfile
import unittest

SCRIPT_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "list_open_todos.py")

OBJECTIVES_TEXT = """# Todo objectives

## Goals

- speed: Load pages faster
  - Done when: the home page loads in a second
- safety: Never lose an upload

## Areas

- upkeep: Keep the code tidy
  - Default for: todo.md
- looks: Look sharp
  - Default for: web_todo/todo.md
"""

ROOT_TODO_TEXT = """# Todo

- [ ] Retry a failed upload
  P2
  S1
  G: safety
- [ ] Cache the home page
  P3
  S3
  G: speed
  A: looks
- [ ] Fix the crash on launch
  P1
  S1
  G: safety
- [ ] Rename the deploy script
  P2
  S4
- [ ] Add a dark theme
  P3
  S5
  A: looks
- [ ] Pick a logo
"""

WORKSPACE_TODO_TEXT = """# Todo

- [ ] Shrink the images
  P2
  S3
  G: speed
- [ ] Trim the footer
  P2
  S4
  G: sped
"""


PICK_MARKER = "\N{HEAVY RIGHT-POINTING ANGLE QUOTATION MARK ORNAMENT}"

EXPECTED_LISTING = f"""Urgent
{PICK_MARKER}   1. P1 S1  root                    Fix the crash on launch

Load pages faster (done when the home page loads in a second)
    2. P2 S3  web                     Shrink the images
    3. P3 S3  root                    Cache the home page

Never lose an upload
    4. P2 S1  root                    Retry a failed upload

Areas: what's left outside the goals (--all lists every todo)
  Keep the code tidy (1)
    5. P2 S4  root                    Rename the deploy script

  Look sharp (2)
    6. P2 S4  web                     Trim the footer
    7. P3 S5  root                    Add a dark theme

1 more open with no priority label
Unknown goal "sped" on: Trim the footer
"""


def run_script(
    directory: str,
    contexts_dir: str,
    options: list[str],
) -> str:
    """
    Runs the script the way the shorthand does.

    :param directory: Repo directory to list.
    :param contexts_dir: Folder holding the personal todo map.
    :param options: Flags to pass (e.g. ["--all"]).
    :return: What it printed.
    """
    result = subprocess.run(
        [sys.executable, SCRIPT_PATH, *options, directory],
        capture_output=True,
        check=True,
        env={**os.environ, "CLAUDE_CONTEXTS_DIR": contexts_dir},
        text=True,
    )
    return result.stdout


class ListOpenTodosTest(unittest.TestCase):
    """Test the `list_open_todos` script."""

    def setUp(self) -> None:
        """Builds a repo hosting its own todos plus a workspace mapped to a second repo."""
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = os.path.realpath(temporary.name)
        self.host = os.path.join(self.base, "host")
        self.mapped = os.path.join(self.base, "mapped")
        self.write(path="host/todo.md", text=ROOT_TODO_TEXT)
        self.write(path="host/todo_objectives.md", text=OBJECTIVES_TEXT)
        self.write(path="host/web_todo/todo.md", text=WORKSPACE_TODO_TEXT)
        self.write(path="mapped/README.md", text="# Mapped\n")
        self.write(
            path="contexts/private-todo-map.md",
            text=f"| `{self.mapped}` | `{self.host}/web_todo/todo.md` |\n",
        )
        for repo in (self.host, self.mapped):
            subprocess.run(["git", "init", "--quiet", repo], check=True)
            subprocess.run(["git", "-C", repo, "add", "--", "."], check=True)

    def write(
        self,
        path: str,
        text: str,
    ) -> None:
        """
        Writes one fixture file.

        :param path: Path under the temporary directory.
        :param text: Contents.
        """
        full_path = os.path.join(self.base, path)
        os.makedirs(os.path.dirname(full_path), exist_ok=True)
        with open(full_path, mode="w", encoding="utf-8") as fixture_file:
            fixture_file.write(text)

    def write_numbered_todos(
        self,
        count: int,
        priority: int,
    ) -> None:
        """
        Replaces the root todo file with numbered todos, all in one area.

        :param count: How many to write.
        :param priority: Priority each one carries (e.g. 3 for P3).
        """
        lines = ["# Todo", ""]
        for number in range(1, count + 1):
            lines.append(f"- [ ] Sweep room {number}")
            lines.append(f"  P{priority}")
            lines.append("  S3")
        self.write(path="host/todo.md", text="\n".join(lines) + "\n")

    def list_todos(
        self,
        directory: str,
        options: list[str],
    ) -> str:
        """
        Lists a fixture repo's todos.

        :param directory: Repo directory to list.
        :param options: Flags to pass.
        :return: What the script printed.
        """
        return run_script(
            directory=directory,
            contexts_dir=os.path.join(self.base, "contexts"),
            options=options,
        )

    def test_goals_then_areas(self) -> None:
        """Ensure list_open_todos lists urgent todos, then goals in file order, then what's left per area."""
        self.assertEqual(self.list_todos(directory=self.host, options=[]), EXPECTED_LISTING)

    def test_long_area_ends_on_hidden_count(self) -> None:
        """Ensure list_open_todos cuts a long area short and counts the rest when --all is absent."""
        self.write_numbered_todos(count=12, priority=3)
        output = self.list_todos(directory=self.host, options=[])
        self.assertIn("  Keep the code tidy (12)\n", output)
        self.assertIn("Sweep room 10\n       (2 more)\n\n  Look sharp (1)\n", output)
        self.assertNotIn("Sweep room 11", output)

    def test_full_area_has_no_hidden_count(self) -> None:
        """Ensure list_open_todos leaves the hidden count off when an area's todos all fit."""
        self.write_numbered_todos(count=10, priority=3)
        output = self.list_todos(directory=self.host, options=[])
        self.assertIn("Sweep room 10\n\n  Look sharp (1)\n", output)

    def test_long_area_keeps_due_soon_todos(self) -> None:
        """Ensure list_open_todos shows every todo due soon when its area runs long."""
        self.write_numbered_todos(count=12, priority=2)
        output = self.list_todos(directory=self.host, options=[])
        self.assertIn("Sweep room 12\n\n  Look sharp (1)\n", output)

    def test_all_expands_areas(self) -> None:
        """Ensure list_open_todos lists every todo in a long area when --all is passed."""
        self.write_numbered_todos(count=12, priority=3)
        output = self.list_todos(directory=self.host, options=["--all"])
        self.assertIn("Sweep room 12\n\n  Look sharp (1)\n", output)

    def test_unowned_file_counts_as_no_area(self) -> None:
        """Ensure list_open_todos still shows a todo when no area owns its file."""
        self.write(path="host/todo_objectives.md", text="## Goals\n\n- speed: Load pages faster\n")
        output = self.list_todos(directory=self.host, options=[])
        self.assertIn("  No area (", output)
        self.assertIn("Rename the deploy script", output)
        self.assertIn('Unknown area "looks" on: Add a dark theme', output)

    def test_mapped_repo_lists_only_its_workspace(self) -> None:
        """Ensure list_open_todos reads only the workspace, ranked by its host's goals, for a mapped repo."""
        output = self.list_todos(directory=self.mapped, options=[])
        self.assertIn(f"a second)\n{PICK_MARKER}   1. P2 S3  web", output)
        self.assertNotIn("Fix the crash on launch", output)

    def test_flat_list_without_objectives(self) -> None:
        """Ensure list_open_todos prints one sorted list when the repo has no objectives file."""
        os.remove(os.path.join(self.host, "todo_objectives.md"))
        output = self.list_todos(directory=self.host, options=[])
        self.assertTrue(output.startswith(f"Open todos\n{PICK_MARKER}   1. P1 S1"))
        self.assertIn("Add a dark theme", output)
        self.assertNotIn("Unknown", output)


if __name__ == "__main__":
    unittest.main()
