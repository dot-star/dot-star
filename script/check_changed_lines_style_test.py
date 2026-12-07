#!/usr/bin/env python3
"""Tests for check_changed_lines_style: every line of a file gets checked."""

import subprocess
import tempfile
import unittest
from pathlib import Path

from check_changed_lines_style import split_lines_as_git_does

SCRIPT_PATH = Path(__file__).resolve().parent / "check_changed_lines_style.py"


class SplitLinesAsGitDoesTest(unittest.TestCase):
    """Test the `split_lines_as_git_does` function."""

    def test_splits_on_newline_only(self) -> None:
        """Ensure split_lines_as_git_does keeps a Unicode line separator and form feed inside their line."""
        self.assertEqual(split_lines_as_git_does(text="a\u2028b\fc\nd\n"), ["a\u2028b\fc", "d"])


class RunTest(unittest.TestCase):
    """End-to-end runs against files in a throwaway directory."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.directory = Path(temp_dir.name)

    def run_check(
        self,
        rule_set: str,
        text: str,
    ) -> subprocess.CompletedProcess[str]:
        """
        Writes `text` to a file and runs one rule set over it.

        :param rule_set: Rule set to run (e.g. "shell").
        :param text: The file's contents.
        :return: The finished process.
        """
        path = self.directory / "foo.sh"
        path.write_text(text, encoding="utf-8")
        return subprocess.run(
            ["python3", str(SCRIPT_PATH), f"--rule-set={rule_set}", str(path)],
            capture_output=True,
            check=False,
            cwd=self.directory,
            text=True,
        )

    def test_reports_a_violation_on_any_line(self) -> None:
        """Ensure a violation is reported with nothing staged and no ref range."""
        result = self.run_check(rule_set="shell", text="f() {\n    local a b\n}\n")

        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stdout.splitlines(),
            [f"{self.directory / 'foo.sh'}:2: [shell-one-local-per-line] declare one variable per `local`"],
        )

    def test_passes_a_clean_file(self) -> None:
        """Ensure a file with no violation passes silently."""
        result = self.run_check(rule_set="shell", text="f() {\n    local a\n}\n")

        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
