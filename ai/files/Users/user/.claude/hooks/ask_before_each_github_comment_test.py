#!/usr/bin/env python3
"""
Tests for ask_before_each_github_comment: which commands wait for approval.

Covers the decision on each command shape and the stdin/stdout contract the
hook exposes to Claude Code.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest

from ask_before_each_github_comment import decide

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ask_before_each_github_comment.py")


class DecideTest(unittest.TestCase):
    """Test the `decide` function."""

    def decide_output(
        self,
        command: str,
    ) -> dict[str, dict[str, str]]:
        """
        Returns the decision for a command, failing the test when there is none.

        :param command: Bash command to decide on.
        :return: Hook output object the command produced.
        """
        decision = decide(command=command)
        self.assertIsNotNone(decision)
        assert decision is not None
        return decision

    def test_returns_none_for_a_command_posting_nothing(self) -> None:
        """Ensure decide returns None for commands that never post a comment."""
        for command in (
            "git status",
            "gh api repos/example-org/example-repo/pulls/1/comments",
            "gh api repos/example-org/example-repo/pulls/1/comments --paginate --jq '.[].body'",
            "gh api --method GET repos/example-org/example-repo/issues/1/comments -f per_page=100",
            "gh api repos/example-org/example-repo/labels -f name=bug",
            "gh api graphql -f query='query { viewer { login } }'",
            "gh pr view 1 --comments",
            "gh pr view 1 && gh pr checks 1",
        ):
            with self.subTest(command=command):
                self.assertIsNone(decide(command=command))

    def test_asks_for_a_lone_reply_and_shows_its_body(self) -> None:
        """Ensure decide asks for a lone review-comment reply and shows the endpoint and body."""
        decision = self.decide_output(
            command='gh api repos/example-org/example-repo/pulls/1/comments/2/replies -f body="thanks, fixed" --jq .html_url'
        )

        self.assertEqual(decision["hookSpecificOutput"]["permissionDecision"], "ask")
        self.assertEqual(
            decision["hookSpecificOutput"]["permissionDecisionReason"],
            "Post this GitHub comment?\n\ngh api repos/example-org/example-repo/pulls/1/comments/2/replies\n\nbody:\nthanks, fixed",
        )

    def test_asks_for_each_posting_shape(self) -> None:
        """Ensure decide asks for every command shape that posts a comment on its own."""
        for command in (
            "gh api repos/example-org/example-repo/issues/1/comments -f body=thanks",
            "gh api repos/example-org/example-repo/issues/1/comments --raw-field=body=thanks",
            "gh api -X PATCH repos/example-org/example-repo/issues/comments/2 -f body=edited",
            "gh api --method DELETE repos/example-org/example-repo/pulls/comments/2",
            "gh api repos/example-org/example-repo/pulls/1/reviews -f event=COMMENT -f body=looks good",
            "gh api graphql -f query='mutation { addPullRequestReviewThreadReply(input: {body: \"ok\"}) { comment { id } } }'",
            "gh pr comment 1 --body thanks",
            "gh issue comment 1 -b thanks",
            "gh pr review 1 --approve",
            "gh api repos/example-org/example-repo/pulls/1/comments/2/replies \\\n    -f body=thanks",
        ):
            with self.subTest(command=command):
                self.assertEqual(self.decide_output(command=command)["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_denies_several_posts_in_one_command(self) -> None:
        """Ensure decide denies a command holding two posts, separated by a newline or an operator."""
        for command in (
            "gh api repos/example-org/example-repo/pulls/1/comments/2/replies -f body=one\ngh api repos/example-org/example-repo/pulls/1/comments/3/replies -f body=two",
            "gh pr comment 1 --body one && gh pr comment 2 --body two",
            "gh issue comment 1 -b one; gh issue comment 2 -b two",
        ):
            with self.subTest(command=command):
                decision = self.decide_output(command=command)
                self.assertEqual(decision["hookSpecificOutput"]["permissionDecision"], "deny")
                self.assertIn("posts 2 GitHub comments", decision["hookSpecificOutput"]["permissionDecisionReason"])

    def test_denies_a_post_chained_with_another_command(self) -> None:
        """Ensure decide denies a post sharing its command with anything else."""
        for command in (
            "R=repos/example-org/example-repo/pulls\ngh api $R/1/comments/2/replies -f body=thanks",
            "gh api repos/example-org/example-repo/issues/1/comments -f body=thanks --jq .html_url; gh pr view 1",
            "gh api repos/example-org/example-repo/issues/1/comments -f body=thanks; for n in 1 2; do gh pr view $n 2>/dev/null; done",
            "gh api repos/example-org/example-repo/issues/1/comments -f body=$(cat reply.md)",
        ):
            with self.subTest(command=command):
                decision = self.decide_output(command=command)
                self.assertEqual(decision["hookSpecificOutput"]["permissionDecision"], "deny")
                self.assertIn(
                    "chains a GitHub comment post", decision["hookSpecificOutput"]["permissionDecisionReason"]
                )

    def test_keeps_separators_inside_a_quoted_body(self) -> None:
        """Ensure decide treats a newline or semicolon inside the quoted body as body text."""
        decision = self.decide_output(
            command='gh api repos/example-org/example-repo/issues/1/comments -f body="first line; still body\nsecond line"'
        )

        self.assertEqual(decision["hookSpecificOutput"]["permissionDecision"], "ask")
        self.assertIn("first line; still body\nsecond line", decision["hookSpecificOutput"]["permissionDecisionReason"])

    def test_shows_a_body_read_from_a_file(self) -> None:
        """Ensure decide reads an @file field and a --body-file into the prompt."""
        with tempfile.NamedTemporaryFile(mode="w", suffix=".md", delete=False) as body_file:
            body_file.write("body from a file")

        self.addCleanup(os.unlink, body_file.name)
        for command in (
            f"gh api repos/example-org/example-repo/issues/1/comments -F body=@{body_file.name}",
            f"gh pr comment 1 --body-file {body_file.name}",
        ):
            with self.subTest(command=command):
                self.assertIn(
                    "body from a file",
                    self.decide_output(command=command)["hookSpecificOutput"]["permissionDecisionReason"],
                )

    def test_asks_when_a_gh_command_cannot_be_parsed(self) -> None:
        """Ensure decide asks for a gh command holding a quote shlex can't close."""
        decision = self.decide_output(command="gh pr comment 1 --body 'unclosed")

        self.assertEqual(decision["hookSpecificOutput"]["permissionDecision"], "ask")


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract."""

    def run_hook(
        self,
        stdin: str,
    ) -> str:
        """
        Runs the hook as Claude Code does and returns what it prints.

        :param stdin: Hook payload fed on stdin.
        :return: The hook's stdout.
        """
        completed = subprocess.run(
            [sys.executable, HOOK_PATH],
            input=stdin,
            capture_output=True,
            text=True,
            check=True,
        )
        return completed.stdout

    def test_prints_the_decision_for_a_post(self) -> None:
        """Ensure the hook prints an ask decision for a lone comment post."""
        payload = {
            "tool_name": "Bash",
            "tool_input": {
                "command": "gh pr comment 1 --body thanks",
            },
        }

        output = json.loads(self.run_hook(stdin=json.dumps(payload)))

        self.assertEqual(output["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_prints_nothing_for_other_commands(self) -> None:
        """Ensure the hook prints nothing for a non-posting command or invalid JSON."""
        payload = {
            "tool_name": "Bash",
            "tool_input": {
                "command": "git status",
            },
        }

        for stdin in (json.dumps(payload), "not json"):
            with self.subTest(stdin=stdin):
                self.assertEqual(self.run_hook(stdin=stdin), "")


if __name__ == "__main__":
    unittest.main()
