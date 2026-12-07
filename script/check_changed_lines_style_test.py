#!/usr/bin/env python3
"""Tests for check_changed_lines_style: only added lines get reported."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

from check_changed_lines_style import parse_added_lines
from check_changed_lines_style import split_lines_as_git_does

SCRIPT_PATH = Path(__file__).resolve().parent / "check_changed_lines_style.py"


def isolated_environment() -> dict[str, str]:
    """
    Returns the environment minus the variables that pin git or pre-commit to the outer repository.

    A commit hook runs with `GIT_INDEX_FILE` and friends set, which would aim
    the throwaway repository's git calls at the real index.

    :return: A copy of `os.environ` without `GIT_*` and `PRE_COMMIT_*` keys.
    """
    environment: dict[str, str] = {}
    for key, value in os.environ.items():
        if key.startswith(("GIT_", "PRE_COMMIT_")):
            continue
        environment[key] = value
    return environment


class ParseAddedLinesTest(unittest.TestCase):
    """Test the `parse_added_lines` function."""

    def test_reads_ranges_and_single_lines(self) -> None:
        """Ensure parse_added_lines expands each hunk's new-side range."""
        diff = "@@ -1,0 +2,3 @@\n+a\n+b\n+c\n@@ -9 +12 @@\n-x\n+y\n"

        self.assertEqual(parse_added_lines(diff=diff), {2, 3, 4, 12})

    def test_skips_pure_deletions(self) -> None:
        """Ensure parse_added_lines adds nothing for a hunk that only deletes."""
        self.assertEqual(parse_added_lines(diff="@@ -3,2 +2,0 @@\n-a\n-b\n"), set())


class SplitLinesAsGitDoesTest(unittest.TestCase):
    """Test the `split_lines_as_git_does` function."""

    def test_splits_on_newline_only(self) -> None:
        """Ensure split_lines_as_git_does keeps a Unicode line separator and form feed inside their line."""
        self.assertEqual(split_lines_as_git_does(text="a\u2028b\fc\nd\n"), ["a\u2028b\fc", "d"])


class StagedRunTest(unittest.TestCase):
    """End-to-end runs against a throwaway repository."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.repo = Path(temp_dir.name)
        self.git("init", "--quiet")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")

    def git(
        self,
        *args: str,
    ) -> None:
        """
        Runs a git command inside the throwaway repository.

        :param args: Git arguments (e.g. "add", "foo.sh").
        """
        subprocess.run(
            ["git", *args],
            capture_output=True,
            check=True,
            cwd=self.repo,
            env=isolated_environment(),
        )

    def run_check(
        self,
        rule_set: str,
        path: str,
        extra_args: list[str],
    ) -> subprocess.CompletedProcess[str]:
        """
        Runs one rule set over one file in the repository.

        :param rule_set: Rule set to run (e.g. "shell").
        :param path: Repo-relative file to check (e.g. "foo.sh").
        :param extra_args: Flags placed before the path (e.g. ["--all-lines"]).
        :return: The finished process.
        """
        return subprocess.run(
            ["python3", str(SCRIPT_PATH), f"--rule-set={rule_set}", *extra_args, path],
            capture_output=True,
            check=False,
            cwd=self.repo,
            env=isolated_environment(),
            text=True,
        )

    def test_reports_only_the_staged_addition(self) -> None:
        """Ensure a changed-lines rule passes old violations and reports the one a staged edit adds."""
        script = self.repo / "foo.sh"
        script.write_text("curl -s a\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")
        script.write_text("curl -s a\ncurl -s b\n", encoding="utf-8")
        self.git("add", "foo.sh")

        result = self.run_check(rule_set="shell", path="foo.sh", extra_args=[])

        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stdout.splitlines(),
            ['foo.sh:2: [shell-curl-user-agent] set `--user-agent` on `curl` (`--user-agent ""` drops the header)'],
        )

    def test_reports_a_full_file_rule_on_an_untouched_line(self) -> None:
        """Ensure a full-file rule reports a committed violation the staged edit never touched."""
        script = self.repo / "foo.sh"
        script.write_text("f() {\n    local a b\n}\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")
        script.write_text("f() {\n    local a b\n}\necho hi\n", encoding="utf-8")
        self.git("add", "foo.sh")

        result = self.run_check(rule_set="shell", path="foo.sh", extra_args=[])

        self.assertEqual(
            result.stdout.splitlines(), ["foo.sh:2: [shell-one-local-per-line] declare one variable per `local`"]
        )

    def test_runs_a_full_file_rule_set_without_added_lines(self) -> None:
        """Ensure a rule set with only full-file rules reports with nothing staged and no ref range."""
        script = self.repo / "foo.sh"
        script.write_text("x=1\n# Set y.\ny=2\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")

        result = self.run_check(rule_set="comments-shell", path="foo.sh", extra_args=[])

        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stderr, "")

    def test_all_lines_reports_the_backlog(self) -> None:
        """Ensure --all-lines reports a committed violation nothing staged touches."""
        script = self.repo / "foo.sh"
        script.write_text("f() {\n    local a b\n}\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")

        backlog = self.run_check(rule_set="shell", path="foo.sh", extra_args=["--all-lines"])

        self.assertEqual(backlog.returncode, 1)

    def test_fails_when_nothing_counts_as_added(self) -> None:
        """Ensure a changed-lines rule with nothing staged and no ref range fails instead of passing unread files."""
        script = self.repo / "foo.sh"
        script.write_text("curl -s a\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")

        result = self.run_check(rule_set="shell", path="foo.sh", extra_args=[])

        self.assertEqual(result.returncode, 2)
        self.assertIn("shell-curl-user-agent", result.stderr)
        self.assertIn("--from-ref", result.stderr)

    def test_reads_added_lines_from_the_ref_range(self) -> None:
        """Ensure a ref range reports the line its commits add, with nothing staged."""
        script = self.repo / "foo.sh"
        script.write_text("curl -s a\n", encoding="utf-8")
        self.git("add", "foo.sh")
        self.git("commit", "--quiet", "--message", "Add foo")
        script.write_text("curl -s a\ncurl -s b\n", encoding="utf-8")
        self.git("commit", "--quiet", "--all", "--message", "Add second curl")
        environment = isolated_environment()
        environment["PRE_COMMIT_FROM_REF"] = "HEAD~1"
        environment["PRE_COMMIT_TO_REF"] = "HEAD"

        result = subprocess.run(
            ["python3", str(SCRIPT_PATH), "--rule-set=shell", "foo.sh"],
            capture_output=True,
            check=False,
            cwd=self.repo,
            env=environment,
            text=True,
        )

        self.assertEqual(
            result.stdout.splitlines(),
            ['foo.sh:2: [shell-curl-user-agent] set `--user-agent` on `curl` (`--user-agent ""` drops the header)'],
        )


if __name__ == "__main__":
    unittest.main()
