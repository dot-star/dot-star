#!/usr/bin/env python3
"""
Tests for check_new_file_names: which staged paths sink a commit.

Each case stages files in a scratch repo and runs the check there with TMPDIR
pointed elsewhere, so the scratch-repo exemption doesn't wave it through.
"""

import os
import subprocess
import sys
import tempfile
import unittest

CHECK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "check_new_file_names.py")


def isolated_environment() -> dict[str, str]:
    """
    Returns the environment minus the variables that pin git to the outer repository.

    A commit hook runs with `GIT_DIR` and friends set, which would aim the
    scratch repo's `git init` at the real repo and turn it bare.

    :return: A copy of `os.environ` without `GIT_*` keys.
    """
    environment: dict[str, str] = {}
    for key, value in os.environ.items():
        if key.startswith("GIT_"):
            continue
        environment[key] = value
    return environment


def git(
    repo: str,
    args: list[str],
) -> None:
    """Run a git command in the scratch repo under a throwaway identity."""
    subprocess.run(
        ["git", "-C", repo, "-c", "user.name=Placeholder", "-c", "user.email=placeholder@localhost", *args],
        capture_output=True,
        check=True,
        env=isolated_environment(),
    )


def write_file(
    repo: str,
    name: str,
) -> None:
    """Create an empty file in the scratch repo."""
    with open(os.path.join(repo, name), "w") as file:
        file.write("")


class CheckNewFileNamesPutTestLastTest(unittest.TestCase):
    """Test the pre-commit check end to end."""

    def setUp(self) -> None:
        """Create a scratch repo and a separate dir to stand in as TMPDIR."""
        self.repo = tempfile.mkdtemp()
        self.other_temp = tempfile.mkdtemp()
        git(repo=self.repo, args=["init", "--quiet"])

    def run_check(self) -> subprocess.CompletedProcess[str]:
        """Run the check in the scratch repo with TMPDIR pointed away from it."""
        return subprocess.run(
            [sys.executable, CHECK_PATH],
            cwd=self.repo,
            check=False,
            env={**isolated_environment(), "TMPDIR": self.other_temp},
            capture_output=True,
            text=True,
        )

    def test_fails_on_an_added_test_first_file(self) -> None:
        """Ensure the check fails when the commit adds a file named test-first."""
        write_file(repo=self.repo, name="test_billing.py")
        git(repo=self.repo, args=["add", "--", "test_billing.py"])

        result = self.run_check()

        self.assertEqual(result.returncode, 1)
        self.assertIn('"billing_test.py"', result.stderr)

    def test_fails_on_a_rename_to_a_test_first_name(self) -> None:
        """Ensure the check fails when the commit renames a file to a test-first name."""
        write_file(repo=self.repo, name="billing_test.py")
        git(repo=self.repo, args=["add", "--", "billing_test.py"])
        git(repo=self.repo, args=["commit", "--quiet", "--no-verify", "--message", "Add billing test"])
        git(repo=self.repo, args=["mv", "billing_test.py", "test_billing.py"])

        result = self.run_check()

        self.assertEqual(result.returncode, 1)

    def test_passes_an_edit_to_an_existing_test_first_file(self) -> None:
        """Ensure the check passes a commit that only edits an existing test-first file."""
        write_file(repo=self.repo, name="test_billing.py")
        git(repo=self.repo, args=["add", "--", "test_billing.py"])
        git(repo=self.repo, args=["commit", "--quiet", "--no-verify", "--message", "Add billing test"])
        with open(os.path.join(self.repo, "test_billing.py"), "w") as file:
            file.write("# edited\n")
        git(repo=self.repo, args=["add", "--", "test_billing.py"])

        result = self.run_check()

        self.assertEqual(result.returncode, 0)

    def test_passes_a_subject_first_file(self) -> None:
        """Ensure the check passes a commit adding a file named subject-first."""
        write_file(repo=self.repo, name="billing_test.py")
        git(repo=self.repo, args=["add", "--", "billing_test.py"])

        result = self.run_check()

        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stderr, "")

    def test_passes_inside_a_scratch_repo(self) -> None:
        """Ensure the check skips a repo under TMPDIR, where tests commit fixture files."""
        write_file(repo=self.repo, name="test_billing.py")
        git(repo=self.repo, args=["add", "--", "test_billing.py"])

        result = subprocess.run(
            [sys.executable, CHECK_PATH],
            cwd=self.repo,
            check=False,
            capture_output=True,
            text=True,
        )

        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
