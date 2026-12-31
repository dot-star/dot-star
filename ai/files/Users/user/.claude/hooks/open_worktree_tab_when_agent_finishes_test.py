#!/usr/bin/env python3
"""
Tests for open_worktree_tab_when_agent_finishes: which worktrees earn a tab and when a tab waits.

Runs against real git worktrees in a temporary folder. The tabs themselves open
through osascript against a live window, so Ghostty's answers are stood in for.
"""

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock
from unittest.mock import patch

import open_status_on_commit_menu
import open_worktree_tab_when_agent_finishes
from open_worktree_tab_when_agent_finishes import has_work_to_review
from open_worktree_tab_when_agent_finishes import queue_file

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"
SESSION_TTY = "/dev/ttys003"
SESSION_WINDOW = "tab-group-1234"
OTHER_WINDOW = "tab-group-5678"


def run_git(
    directory: Path,
    args: list[str],
) -> None:
    """
    Run git in a directory under a throwaway identity.

    :param directory: Directory to run in.
    :param args: Arguments after `git` (e.g. `["init"]`).
    """
    identity = ["-c", "user.name=Foo", "-c", "user.email=foo@example.com"]
    subprocess.run(
        ["git", "-C", str(directory), *identity, *args],
        capture_output=True,
        check=True,
    )


class WorktreeTestCase(unittest.TestCase):
    """Give each test a repo with one linked worktree and its own state folder."""

    def setUp(self) -> None:
        temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(temp_dir.cleanup)
        self.root = Path(temp_dir.name).resolve()
        self.state_dir = self.root / "state"
        self.worktree = self.root / "agent-worktree"

        repo = self.root / "repo"
        repo.mkdir()
        run_git(directory=repo, args=["init"])
        run_git(directory=repo, args=["commit", "--allow-empty", "--message", "Add foo"])
        run_git(directory=repo, args=["worktree", "add", "-b", "agent-branch", str(self.worktree)])

        for patcher in [
            patch.object(open_worktree_tab_when_agent_finishes, "STATE_DIR", self.state_dir),
            patch.object(open_status_on_commit_menu, "LOG_FILE", self.root / "open_status.log"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)


class HasWorkToReviewTest(WorktreeTestCase):
    """Test the `has_work_to_review` function."""

    def test_returns_false_for_an_untouched_worktree(self) -> None:
        """Ensure has_work_to_review returns False when the worktree matches the branch it started from."""
        self.assertFalse(has_work_to_review(worktree=str(self.worktree)))

    def test_returns_true_for_an_uncommitted_file(self) -> None:
        """Ensure has_work_to_review returns True when a file is uncommitted."""
        (self.worktree / "foo.txt").write_text("foo")
        self.assertTrue(has_work_to_review(worktree=str(self.worktree)))

    def test_returns_true_for_a_commit_of_its_own(self) -> None:
        """Ensure has_work_to_review returns True when only the worktree's branch holds a commit."""
        run_git(directory=self.worktree, args=["commit", "--allow-empty", "--message", "Add bar"])
        self.assertTrue(has_work_to_review(worktree=str(self.worktree)))

    def test_returns_true_for_a_pushed_commit(self) -> None:
        """Ensure has_work_to_review returns True when the branch's own remote copy holds the commit too."""
        run_git(directory=self.worktree, args=["commit", "--allow-empty", "--message", "Add bar"])
        run_git(directory=self.worktree, args=["update-ref", "refs/remotes/origin/agent-branch", "HEAD"])
        self.assertTrue(has_work_to_review(worktree=str(self.worktree)))

    def test_returns_false_for_a_landed_commit(self) -> None:
        """Ensure has_work_to_review returns False when another branch already holds the commit."""
        run_git(directory=self.worktree, args=["commit", "--allow-empty", "--message", "Add bar"])
        run_git(directory=self.worktree, args=["branch", "landed"])
        self.assertFalse(has_work_to_review(worktree=str(self.worktree)))

    def test_returns_false_for_a_removed_worktree(self) -> None:
        """Ensure has_work_to_review returns False when the worktree's folder is gone."""
        self.assertFalse(has_work_to_review(worktree=str(self.root / "gone")))


@patch.dict(os.environ, {"TERM_PROGRAM": "ghostty"})
@patch.object(open_worktree_tab_when_agent_finishes, "controlling_tty", return_value=SESSION_TTY)
@patch.object(open_worktree_tab_when_agent_finishes, "ghostty_window_for_tty", return_value=SESSION_WINDOW)
@patch.object(open_worktree_tab_when_agent_finishes, "front_window_id")
@patch.object(open_worktree_tab_when_agent_finishes, "run_osascript", return_value="opened 1")
class MainTest(WorktreeTestCase):
    """Test the `main` function, from each event to the tab it opens or holds."""

    def setUp(self) -> None:
        super().setUp()
        (self.worktree / "foo.txt").write_text("foo")

    def run_hook(
        self,
        event_name: str,
        metadata: dict[str, str],
    ) -> None:
        """
        Run the hook on an event of the session.

        :param event_name: Event passed as argv[1] (e.g. "SubagentStop").
        :param metadata: What Claude Code recorded about the agent (e.g. `{"worktreePath": "/foo"}`).
        """
        transcript = self.root / "agent-1234567.jsonl"
        transcript.with_suffix(".meta.json").write_text(json.dumps(metadata))
        event = {
            "agent_transcript_path": str(transcript),
            "session_id": SESSION_ID,
        }

        with (
            patch.object(sys, "argv", ["hook.py", event_name]),
            patch.object(sys, "stdin", io.StringIO(json.dumps(event))),
        ):
            open_worktree_tab_when_agent_finishes.main()

    def test_opens_the_worktree_when_the_window_is_in_front(
        self,
        mock_run_osascript: MagicMock,
        mock_front_window_id: MagicMock,
        *_: MagicMock,
    ) -> None:
        """Ensure main opens the agent's worktree in the session's window when that window is in front."""
        mock_front_window_id.return_value = SESSION_WINDOW
        self.run_hook(event_name="SubagentStop", metadata={"worktreePath": str(self.worktree)})
        self.assertEqual(
            mock_run_osascript.call_args.kwargs["args"],
            [SESSION_WINDOW, SESSION_TTY, str(self.worktree)],
        )
        self.assertEqual(queue_file(session_id=SESSION_ID).read_text(), "")

    def test_holds_the_tab_until_a_prompt_in_the_window(
        self,
        mock_run_osascript: MagicMock,
        mock_front_window_id: MagicMock,
        *_: MagicMock,
    ) -> None:
        """Ensure main holds the tab when another window is in front, then opens it on the next prompt."""
        mock_front_window_id.return_value = OTHER_WINDOW
        self.run_hook(event_name="SubagentStop", metadata={"worktreePath": str(self.worktree)})
        mock_run_osascript.assert_not_called()

        mock_front_window_id.return_value = SESSION_WINDOW
        self.run_hook(event_name="UserPromptSubmit", metadata={})
        self.assertEqual(
            mock_run_osascript.call_args.kwargs["args"],
            [SESSION_WINDOW, SESSION_TTY, str(self.worktree)],
        )

    def test_holds_a_worktree_once(
        self,
        _mock_run_osascript: MagicMock,
        mock_front_window_id: MagicMock,
        *_: MagicMock,
    ) -> None:
        """Ensure main queues a worktree once when its agent stops twice while the tab is held."""
        mock_front_window_id.return_value = OTHER_WINDOW
        self.run_hook(event_name="SubagentStop", metadata={"worktreePath": str(self.worktree)})
        self.run_hook(event_name="SubagentStop", metadata={"worktreePath": str(self.worktree)})
        self.assertEqual(queue_file(session_id=SESSION_ID).read_text(), f"{self.worktree}\n")

    def test_skips_an_agent_without_a_worktree(
        self,
        mock_run_osascript: MagicMock,
        mock_front_window_id: MagicMock,
        *_: MagicMock,
    ) -> None:
        """Ensure main opens nothing when the agent had no worktree of its own."""
        mock_front_window_id.return_value = SESSION_WINDOW
        self.run_hook(event_name="SubagentStop", metadata={"agentType": "Explore"})
        mock_run_osascript.assert_not_called()

    def test_deletes_the_queue_at_session_end(
        self,
        _mock_run_osascript: MagicMock,
        mock_front_window_id: MagicMock,
        *_: MagicMock,
    ) -> None:
        """Ensure main deletes the queue when the session ends."""
        mock_front_window_id.return_value = OTHER_WINDOW
        self.run_hook(event_name="SubagentStop", metadata={"worktreePath": str(self.worktree)})
        self.run_hook(event_name="SessionEnd", metadata={})
        self.assertFalse(queue_file(session_id=SESSION_ID).exists())


if __name__ == "__main__":
    unittest.main()
