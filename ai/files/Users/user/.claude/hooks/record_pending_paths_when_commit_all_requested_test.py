#!/usr/bin/env python3
"""
Tests for record_pending_paths_when_commit_all_requested: which prompts hand over pending paths and what gets saved.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import PurePosixPath

from record_pending_paths_when_commit_all_requested_rules import asks_to_commit_all
from record_pending_paths_when_commit_all_requested_rules import handed_over_paths_file
from record_pending_paths_when_commit_all_requested_rules import paths_from_porcelain
from record_pending_paths_when_commit_all_requested_rules import repository_root

HOOK_PATH = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "record_pending_paths_when_commit_all_requested.py"
)

# Use a non-hex id, so the session dir it maps to can never belong to a real session.
SESSION_ID = "zzzzzzz-test"


class AsksToCommitAllTest(unittest.TestCase):
    """Test the `asks_to_commit_all` function."""

    def test_matches_commit_all_prompts(self) -> None:
        """Ensure asks_to_commit_all accepts `ca` alone or with trailing tokens."""
        for prompt in ("ca", "ca nw", "CA nw", "  ca  "):
            with self.subTest(prompt=prompt):
                self.assertTrue(asks_to_commit_all(prompt=prompt))

    def test_ignores_other_prompts(self) -> None:
        """Ensure asks_to_commit_all rejects prompts that only mention `ca` or open on another word."""
        for prompt in ("", "c", "cancel that", "commit ca", "cs nwt"):
            with self.subTest(prompt=prompt):
                self.assertFalse(asks_to_commit_all(prompt=prompt))


class PathsFromPorcelainTest(unittest.TestCase):
    """Test the `paths_from_porcelain` function."""

    def test_reads_plain_and_renamed_records(self) -> None:
        """Ensure paths_from_porcelain lists modified, untracked and both sides of a rename."""
        output = " M a.py\0?? dir/new file.md\0R  moved.py\0original.py\0 D gone.py\0"
        self.assertEqual(
            paths_from_porcelain(output=output),
            ["a.py", "dir/new file.md", "moved.py", "original.py", "gone.py"],
        )

    def test_reads_empty_output(self) -> None:
        """Ensure paths_from_porcelain returns nothing for a clean tree."""
        self.assertEqual(paths_from_porcelain(output=""), [])


class RepositoryRootTest(unittest.TestCase):
    """Test the `repository_root` function."""

    def test_strips_prefix_from_cwd(self) -> None:
        """Ensure repository_root climbs one level per prefix segment, keeping the cwd's spelling."""
        self.assertEqual(
            repository_root(cwd="/home/me/.dots/sub/dir", prefix="sub/dir/"), PurePosixPath("/home/me/.dots")
        )

    def test_keeps_cwd_at_root(self) -> None:
        """Ensure repository_root returns the cwd itself when the prefix is empty."""
        self.assertEqual(repository_root(cwd="/repo", prefix=""), PurePosixPath("/repo"))


class HookContractTest(unittest.TestCase):
    """Test the hook script end to end against a scratch repository."""

    def setUp(self) -> None:
        """Build a repository with one committed file, then leave it modified beside an untracked one."""
        self.repo = tempfile.mkdtemp()
        target = handed_over_paths_file(session_id=SESSION_ID)
        assert target is not None
        self.target = target
        self.addCleanup(shutil.rmtree, self.repo)
        self.addCleanup(shutil.rmtree, str(self.target.parent), True)

        self.write(name="tracked.py", text="one\n")
        self.git(arguments=["init", "--quiet"])
        self.git(arguments=["add", "--", "tracked.py"])
        self.git(arguments=["commit", "--quiet", "--no-verify", "--message", "Add file"])
        self.write(name="tracked.py", text="two\n")
        self.write(name="untracked.md", text="new\n")

    def write(
        self,
        name: str,
        text: str,
    ) -> None:
        """
        Writes a file in the scratch repository.

        :param name: File name relative to the repository.
        :param text: Content to write.
        """
        with open(os.path.join(self.repo, name), "w") as handle:
            handle.write(text)

    def git(
        self,
        arguments: list[str],
    ) -> None:
        """
        Runs git in the scratch repository, clear of any `GIT_*` variable a commit hook passes on.

        :param arguments: Words after `git` (e.g. `["init"]`).
        """
        environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        subprocess.run(
            ["git", "-C", self.repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@localhost", *arguments],
            check=True,
            env=environment,
        )

    def run_hook(
        self,
        prompt: str,
    ) -> None:
        """
        Runs the hook script on a prompt submitted from the scratch repository.

        :param prompt: Prompt the user typed.
        """
        payload = {
            "cwd": self.repo,
            "hook_event_name": "UserPromptSubmit",
            "prompt": prompt,
            "session_id": SESSION_ID,
        }
        subprocess.run([sys.executable, HOOK_PATH], input=json.dumps(payload), text=True, check=True)

    def test_saves_pending_paths_on_commit_all(self) -> None:
        """Ensure the hook saves every pending path, absolute under the cwd's spelling, on a `ca` prompt."""
        self.run_hook(prompt="ca nw")
        self.assertEqual(
            sorted(self.target.read_text().split("\n")),
            ["", f"{self.repo}/tracked.py", f"{self.repo}/untracked.md"],
        )

    def test_saves_nothing_for_other_prompts(self) -> None:
        """Ensure the hook leaves no list behind for a prompt that hands nothing over."""
        self.run_hook(prompt="fix the bug")
        self.assertFalse(self.target.exists())


if __name__ == "__main__":
    unittest.main()
