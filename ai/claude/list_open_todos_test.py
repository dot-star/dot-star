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

- speed: Load pages faster
- safety: Never lose an upload
"""

ROOT_TODO_TEXT = """# Todo

- [ ] Retry a failed upload
  P2
  S1
  O: safety
- [ ] Cache the home page
  P3
  S3
  O: speed
- [ ] Fix the crash on launch
  P1
  S1
  O: safety
- [ ] Rename the deploy script
  P2
  S4
- [ ] Add a dark theme
  P3
  S5
- [ ] Pick a logo
"""

WORKSPACE_TODO_TEXT = """# Todo

- [ ] Shrink the images
  P2
  S3
  O: speed
- [ ] Trim the footer
  P2
  S4
  O: sped
"""


PICK_MARKER = "\N{HEAVY RIGHT-POINTING ANGLE QUOTATION MARK ORNAMENT}"

EXPECTED_LISTING = f"""Urgent
{PICK_MARKER}   1. P1 S1  root                    Fix the crash on launch

Load pages faster
    2. P2 S3  web                     Shrink the images
    3. P3 S3  root                    Cache the home page

Never lose an upload
    4. P2 S1  root                    Retry a failed upload

No objective (+1 below P2; --all lists them)
    5. P2 S4  root                    Rename the deploy script
    6. P2 S4  web                     Trim the footer

1 more open with no priority label
Unknown objective "sped" on: Trim the footer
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

    def test_groups_follow_objective_order(self) -> None:
        """Ensure list_open_todos puts urgent todos first, then each objective in file order."""
        self.assertEqual(self.list_todos(directory=self.host, options=[]), EXPECTED_LISTING)

    def test_all_lists_low_priority_unassigned(self) -> None:
        """Ensure list_open_todos shows low-priority todos with no objective when --all is passed."""
        output = self.list_todos(directory=self.host, options=["--all"])
        self.assertIn("Add a dark theme", output)
        self.assertNotIn("below P2", output)

    def test_mapped_repo_lists_only_its_workspace(self) -> None:
        """Ensure list_open_todos reads only the workspace, ranked by its host's objectives, for a mapped repo."""
        output = self.list_todos(directory=self.mapped, options=[])
        self.assertIn(f"Load pages faster\n{PICK_MARKER}   1. P2 S3  web", output)
        self.assertNotIn("Fix the crash on launch", output)

    def test_flat_list_without_objectives(self) -> None:
        """Ensure list_open_todos prints one sorted list when the repo has no objectives file."""
        os.remove(os.path.join(self.host, "todo_objectives.md"))
        output = self.list_todos(directory=self.host, options=[])
        self.assertTrue(output.startswith(f"Open todos\n{PICK_MARKER}   1. P1 S1"))
        self.assertIn("Add a dark theme", output)
        self.assertNotIn("Unknown objective", output)


if __name__ == "__main__":
    unittest.main()
