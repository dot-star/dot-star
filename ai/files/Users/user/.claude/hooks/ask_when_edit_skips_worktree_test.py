#!/usr/bin/env python3
"""
Tests for ask_when_edit_skips_worktree: which edits land in a main checkout the session should leave alone.

Covers the decision on hand-built checkouts and the hook end to end against a
real repository with a linked worktree.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from typing import Any

from ask_when_edit_skips_worktree_rules import Checkout
from ask_when_edit_skips_worktree_rules import ask_reason
from ask_when_edit_skips_worktree_rules import edited_paths
from ask_when_edit_skips_worktree_rules import has_foreign_edits
from ask_when_edit_skips_worktree_rules import is_waived
from ask_when_edit_skips_worktree_rules import porcelain_paths

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ask_when_edit_skips_worktree.py")

MAIN = Checkout(common_dir="/r/foo/.git", git_dir="/r/foo/.git", top_level="/r/foo")
LINKED = Checkout(
    common_dir="/r/foo/.git", git_dir="/r/foo/.git/worktrees/bar", top_level="/r/foo/.claude/worktrees/bar"
)
OTHER = Checkout(common_dir="/r/baz/.git", git_dir="/r/baz/.git", top_level="/r/baz")


class IsWaivedTest(unittest.TestCase):
    """Test the `is_waived` function."""

    def test_finds_nw_mid_sentence(self) -> None:
        """Ensure is_waived reads `nw` anywhere in a prompt."""
        self.assertTrue(is_waived(["fix the typo nw please"]))

    def test_finds_nwt_in_any_case(self) -> None:
        """Ensure is_waived accepts a dictated `NWT`."""
        self.assertTrue(is_waived(["NWT tweak the dots"]))

    def test_ignores_nw_inside_a_word_or_path(self) -> None:
        """Ensure is_waived skips `nw` inside a word or a path segment."""
        self.assertFalse(is_waived(["open nwjs and ~/foo/nw/bar"]))

    def test_finds_nw_ending_a_sentence(self) -> None:
        """Ensure is_waived reads `nw` followed by a sentence's closing period."""
        self.assertTrue(is_waived(["edit it in place, nw."]))

    def test_ignores_nw_as_a_file_name(self) -> None:
        """Ensure is_waived skips `nw` opening a file name with an extension."""
        self.assertFalse(is_waived(["open nw.py"]))

    def test_returns_false_without_prompts(self) -> None:
        """Ensure is_waived returns False for a session with no prompts."""
        self.assertFalse(is_waived([]))

    def test_carries_the_waiver_through_short_follow_ups(self) -> None:
        """Ensure a short reply after a waived request keeps the waiver."""
        self.assertTrue(is_waived(["fix the typo in the prompt colors nw", "c", "refix and retry"]))

    def test_ends_the_waiver_at_the_next_request(self) -> None:
        """Ensure a later request without `nw` re-defaults to the worktree."""
        prompts = [
            "fix the typo in the prompt colors nw",
            "c",
            "now add a retry to the upload script when the network drops",
        ]
        self.assertFalse(is_waived(prompts))

    def test_waives_a_follow_up_that_carries_nw(self) -> None:
        """Ensure a short reply carrying `nw` waives the request it follows."""
        self.assertTrue(is_waived(["add a retry to the upload script when the network drops", "nw"]))


class PendingEditsTest(unittest.TestCase):
    """Test `edited_paths`, `porcelain_paths` and `has_foreign_edits`."""

    def test_edited_paths_keeps_only_edit_calls(self) -> None:
        """Ensure edited_paths reads `file_path` from edit calls and skips other tools."""
        uses = [
            {"input": {"file_path": "/tmp/a.lua"}, "name": "Edit"},
            {"input": {"file_path": "/tmp/b.lua"}, "name": "Read"},
            {"input": {"file_path": "relative.lua"}, "name": "Write"},
        ]
        self.assertEqual(edited_paths(uses), {os.path.realpath("/tmp/a.lua")})

    def test_porcelain_paths_reads_both_sides_of_a_rename(self) -> None:
        """Ensure porcelain_paths lists a rename's origin as well as its new path."""
        output = " M a.lua\0R  new.lua\0old.lua\0?? dir/c.lua\0"
        self.assertEqual(
            porcelain_paths(output, top_level="/repo"),
            ["/repo/a.lua", "/repo/new.lua", "/repo/old.lua", "/repo/dir/c.lua"],
        )

    def test_ignores_the_sessions_own_edits(self) -> None:
        """Ensure has_foreign_edits skips files the session edited itself."""
        self.assertFalse(has_foreign_edits(["/repo/a.lua"], own_edits={"/repo/a.lua"}))

    def test_counts_someone_elses_edit(self) -> None:
        """Ensure has_foreign_edits flags a pending file the session never touched."""
        self.assertTrue(has_foreign_edits(["/repo/a.lua", "/repo/b.lua"], own_edits={"/repo/a.lua"}))

    def test_counts_an_unknown_state_as_foreign(self) -> None:
        """Ensure has_foreign_edits treats a failed `git status` as pending work."""
        self.assertTrue(has_foreign_edits(None, own_edits=set()))


class AskReasonTest(unittest.TestCase):
    """Test the `ask_reason` function."""

    def test_asks_for_an_unwaived_main_checkout_edit(self) -> None:
        """Ensure ask_reason asks when the session edits its own main checkout with no waiver."""
        reason = ask_reason(target=MAIN, session=MAIN, file_path="/r/foo/a.py", waived=False, main_checkout_dirty=False)
        self.assertIn("nw", reason or "")

    def test_asks_when_a_worktree_session_edits_the_main_checkout(self) -> None:
        """Ensure ask_reason asks when the session works in a worktree but edits the main copy."""
        reason = ask_reason(
            target=MAIN, session=LINKED, file_path="/r/foo/a.py", waived=False, main_checkout_dirty=False
        )
        self.assertIn("worktree's copy", reason or "")

    def test_allows_a_worktree_edit(self) -> None:
        """Ensure ask_reason allows an edit inside a linked worktree."""
        file_path = "/r/foo/.claude/worktrees/bar/a.py"
        self.assertIsNone(
            ask_reason(target=LINKED, session=MAIN, file_path=file_path, waived=False, main_checkout_dirty=False)
        )

    def test_allows_another_repos_main_checkout(self) -> None:
        """Ensure ask_reason allows editing another repo in place."""
        self.assertIsNone(
            ask_reason(target=OTHER, session=MAIN, file_path="/r/baz/a.py", waived=False, main_checkout_dirty=False)
        )

    def test_allows_a_waived_edit(self) -> None:
        """Ensure ask_reason allows a main checkout edit after an `nw` waiver."""
        self.assertIsNone(
            ask_reason(target=MAIN, session=MAIN, file_path="/r/foo/a.py", waived=True, main_checkout_dirty=False)
        )

    def test_allows_a_hammerspoon_edit_in_a_clean_checkout(self) -> None:
        """Ensure ask_reason allows a Hammerspoon module edit while the main checkout is clean."""
        file_path = "/r/foo/tools/hammerspoon/dots.lua"
        self.assertIsNone(
            ask_reason(target=MAIN, session=MAIN, file_path=file_path, waived=False, main_checkout_dirty=False)
        )

    def test_asks_for_a_hammerspoon_edit_in_a_dirty_checkout(self) -> None:
        """Ensure ask_reason asks for a Hammerspoon edit when the main checkout holds pending edits."""
        file_path = "/r/foo/tools/hammerspoon/dots.lua"
        self.assertIsNotNone(
            ask_reason(target=MAIN, session=MAIN, file_path=file_path, waived=False, main_checkout_dirty=True)
        )

    def test_allows_a_path_outside_git(self) -> None:
        """Ensure ask_reason allows an edit outside any repository."""
        self.assertIsNone(
            ask_reason(target=None, session=MAIN, file_path="/tmp/a.txt", waived=False, main_checkout_dirty=False)
        )


class HookContractTest(unittest.TestCase):
    """Test the hook end to end against a real repository and worktree."""

    def setUp(self) -> None:
        """Create a repository with one commit and a linked worktree."""
        self.scratch = tempfile.TemporaryDirectory()
        self.root = os.path.realpath(self.scratch.name)
        self.repo = os.path.join(self.root, "repo")
        self.worktree = os.path.join(self.repo, ".claude", "worktrees", "bar")
        self.git("init", "--quiet", self.repo)
        with open(os.path.join(self.repo, "a.txt"), "w", encoding="utf-8") as handle:
            handle.write("a\n")

        self.git("-C", self.repo, "add", "a.txt")
        self.git(
            "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "--quiet", "--message=one"
        )
        self.git("-C", self.repo, "worktree", "add", "--quiet", self.worktree)

        # Ignore the worktree folder the way the real repo does, so it never shows as a pending edit.
        with open(os.path.join(self.repo, ".git", "info", "exclude"), "a", encoding="utf-8") as handle:
            handle.write(".claude/\n")
        self.transcript = os.path.join(self.root, "transcript.jsonl")

    def tearDown(self) -> None:
        """Remove the scratch repository."""
        self.scratch.cleanup()

    def git(
        self,
        *args: str,
    ) -> None:
        """
        Runs git and fails the test on error.

        :param args: Arguments after `git`.
        """
        subprocess.run(["git", *args], check=True, capture_output=True)

    def write_prompts(
        self,
        prompts: list[str],
    ) -> None:
        """
        Writes a transcript holding the given user prompts.

        :param prompts: Prompt texts, oldest first.
        """
        with open(self.transcript, "w", encoding="utf-8") as handle:
            handle.writelines(
                json.dumps({"message": {"content": prompt, "role": "user"}, "type": "user"}) + "\n"
                for prompt in prompts
            )

    def write_own_edit(
        self,
        prompt: str,
        file_path: str,
    ) -> None:
        """
        Writes a transcript holding one prompt and the session's own Edit of a file.

        :param prompt: Prompt text.
        :param file_path: File the session edited.
        """
        edit = {"id": "toolu_1", "input": {"file_path": file_path}, "name": "Edit", "type": "tool_use"}
        with open(self.transcript, "w", encoding="utf-8") as handle:
            handle.write(json.dumps({"message": {"content": prompt, "role": "user"}, "type": "user"}) + "\n")
            handle.write(json.dumps({"message": {"content": [edit], "role": "assistant"}, "type": "assistant"}) + "\n")

    def add_hammerspoon_module(self) -> str:
        """
        Commits a Hammerspoon module to the main checkout, then edits it there.

        :return: The module's path.
        """
        module = os.path.join(self.repo, "tools", "hammerspoon", "dots.lua")
        os.makedirs(os.path.dirname(module))
        with open(module, "w", encoding="utf-8") as handle:
            handle.write("return 1\n")

        self.git("-C", self.repo, "add", "tools")
        self.git(
            "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "--quiet", "--message=two"
        )
        with open(module, "w", encoding="utf-8") as handle:
            handle.write("return 2\n")

        return module

    def run_hook(
        self,
        payload: dict[str, Any],
    ) -> str:
        """
        Runs the hook with a payload on stdin.

        :param payload: Hook payload.
        :return: The hook's stdout.
        """
        result = subprocess.run(
            [
                sys.executable,
                HOOK_PATH,
            ],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout

    def payload(
        self,
        cwd: str,
        file_path: str,
    ) -> dict[str, Any]:
        """
        Builds a PreToolUse Write payload.

        :param cwd: Session working directory.
        :param file_path: File the Write targets.
        :return: The payload.
        """
        return {
            "cwd": cwd,
            "tool_input": {"content": "b\n", "file_path": file_path},
            "tool_name": "Write",
            "transcript_path": self.transcript,
        }

    def test_asks_for_a_main_checkout_write(self) -> None:
        """Ensure the hook asks before a Write into the session's own main checkout."""
        self.write_prompts(["add a file"])
        output = json.loads(
            self.run_hook(self.payload(cwd=self.repo, file_path=os.path.join(self.repo, "new", "b.txt")))
        )
        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_stays_silent_for_a_worktree_write(self) -> None:
        """Ensure the hook allows a Write into the linked worktree."""
        self.write_prompts(["add a file"])
        self.assertEqual(
            self.run_hook(self.payload(cwd=self.worktree, file_path=os.path.join(self.worktree, "b.txt"))), ""
        )

    def test_stays_silent_after_a_waiver(self) -> None:
        """Ensure the hook allows a main checkout Write after an `nw` prompt."""
        self.write_prompts(["add a file nw", "and another"])
        self.assertEqual(self.run_hook(self.payload(cwd=self.repo, file_path=os.path.join(self.repo, "b.txt"))), "")

    def test_allows_a_second_hammerspoon_edit_after_the_sessions_first(self) -> None:
        """Ensure the session's own pending Hammerspoon edit doesn't block its next one."""
        module = self.add_hammerspoon_module()
        self.write_own_edit("move the dots", module)
        self.assertEqual(self.run_hook(self.payload(cwd=self.repo, file_path=module)), "")

    def test_asks_for_a_hammerspoon_edit_beside_someone_elses(self) -> None:
        """Ensure a pending file the session never touched still blocks a Hammerspoon edit."""
        module = self.add_hammerspoon_module()
        with open(os.path.join(self.repo, "theirs.txt"), "w", encoding="utf-8") as handle:
            handle.write("theirs\n")

        self.write_own_edit("move the dots", module)
        output = json.loads(self.run_hook(self.payload(cwd=self.repo, file_path=module)))
        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_stays_silent_for_an_ignored_file(self) -> None:
        """Ensure the hook allows a main checkout Write to a file git ignores."""
        with open(os.path.join(self.repo, ".gitignore"), "w", encoding="utf-8") as handle:
            handle.write("/private-*\n")

        self.write_prompts(prompts=["add a file"])
        payload = self.payload(cwd=self.repo, file_path=os.path.join(self.repo, "private-notes.md"))
        self.assertEqual(self.run_hook(payload=payload), "")

    def test_asks_for_a_tracked_file_matching_an_ignore_pattern(self) -> None:
        """Ensure the hook asks before a Write to a tracked file an ignore pattern also matches."""
        with open(os.path.join(self.repo, ".gitignore"), "w", encoding="utf-8") as handle:
            handle.write("/a.txt\n")

        self.write_prompts(prompts=["edit a file"])
        payload = self.payload(cwd=self.repo, file_path=os.path.join(self.repo, "a.txt"))
        output = json.loads(self.run_hook(payload=payload))
        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_stays_silent_outside_git(self) -> None:
        """Ensure the hook allows a Write outside any repository."""
        self.write_prompts(["add a file"])
        self.assertEqual(self.run_hook(self.payload(cwd=self.repo, file_path=os.path.join(self.root, "loose.txt"))), "")


if __name__ == "__main__":
    unittest.main()
