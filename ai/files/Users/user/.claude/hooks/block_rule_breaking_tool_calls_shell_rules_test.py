#!/usr/bin/env python3
"""
Tests for block_rule_breaking_tool_calls_shell_rules: which command spellings each rule stops.

Each `*_DENIED` and `*_ALLOWED` table holds one case per row, led by a label the
failure message shows.
"""

import unittest

from block_rule_breaking_tool_calls_parse import ParsedCommand
from block_rule_breaking_tool_calls_parse import parse_command
from block_rule_breaking_tool_calls_shell_rules import check_background_trim
from block_rule_breaking_tool_calls_shell_rules import check_native_flag_pipes

NATIVE_FLAG_PIPES_DENIED = [
    (
        "gh api piped into base64 --decode",
        "gh api repos/example-org/example-repo/contents/deploy.yml --jq '.content' | base64 --decode",
    ),
    (
        "gh api piped into the short base64 -d",
        "gh api repos/example-org/example-repo/contents/deploy.yml --jq '.content' | base64 -d",
    ),
    (
        "gh api piped into base64 through an intervening stage",
        "gh api repos/example-org/example-repo/contents/deploy.yml --jq '.content' | tr -d '\\n' | base64 --decode",
    ),
    ("gh api piped into jq", "gh api repos/example-org/example-repo/contents/deploy.yml | jq -r '.content'"),
    ("gh api piped into jq with no flags of its own", "gh api user | jq '.login'"),
    ("git log --oneline piped into head", "git log --oneline | head -20"),
    ("git log --oneline piped into the -n form of head", "git log --oneline | head -n 20"),
    ("git log --oneline piped into the long-flag form of head", "git log --oneline --author=someone | head --lines=5"),
]

NATIVE_FLAG_PIPES_ALLOWED = [
    (
        "the folded form keeps its pipe inside the jq expression",
        "gh api repos/example-org/example-repo/contents/deploy.yml --jq '.content | @base64d'",
    ),
    ("gh api with --jq and no pipe", "gh api repos/example-org/example-repo/contents/deploy.yml --jq '.content'"),
    ("a bare gh api fetch", "gh api user"),
    ("an endpoint path naming base64 is not a pipe stage", "gh api repos/example-org/example-repo/contents/base64.yml"),
    ("base64 downstream of a command other than gh api", "cat payload.txt | base64 --decode"),
    ("jq downstream of curl, which has no --jq of its own", "curl --silent https://example.com/data.json | jq '.name'"),
    ("gh pr view is outside the gh api scope", "gh pr view 1 --json files | jq '.files'"),
    ("git log already capped by --max-count", "git log --oneline --max-count=20"),
    ("git log without --oneline prints several lines per commit", "git log | head -20"),
    ("the graph decoration breaks one line per commit", "git log --oneline --graph | head -20"),
    (
        "head truncating a downstream stage is not the same cap",
        "git log --oneline | grep --invert-match Merge | head -20",
    ),
]

BACKGROUND_TRIM_DENIED = [
    ("background command piped into tail", 'php generate_report.php --from="January 2027" 2>&1 | tail -40', True),
    ("background command piped into the long-flag form of tail", "npm test | tail --lines=20", True),
    ("background command piped into bare tail", "make build | tail", True),
    ("background command piped into head", "make build | head -n 50", True),
    (
        "background command trimmed after another stage, with trailing spaces",
        "make build 2>&1 | grep --invert-match warning | tail -20  ",
        True,
    ),
    ("background trim followed by another command after ;", "make build | tail -40; echo done", True),
    ("background trim followed by another command after &&", "make build | tail -40 && echo done", True),
    ("background trim followed by another command after ||", "make build | head -n 5 || echo failed", True),
    ("background trim followed by another command on the next line", "make build | tail -40\nls | grep build", True),
]

BACKGROUND_TRIM_ALLOWED = [
    ("foreground command piped into tail", "make build 2>&1 | tail -40", False),
    ("background command with no trim", "make build 2>&1", True),
    ("background command whose trim feeds a later stage", "make build | tail -40 | grep error", True),
    ("background tail of a file, not a trim", "tail -f server.log", True),
    ("background chain with no trim", "make build || make clean", True),
]


def parse(command: str) -> ParsedCommand:
    """
    Parses a command the test knows is balanced.

    :param command: Bash command.
    :return: The parsed command.
    """
    parsed = parse_command(command=command)
    assert parsed is not None
    return parsed


class NativeFlagPipesTest(unittest.TestCase):
    """Test the `check_native_flag_pipes` function."""

    def test_denies_pipe_redoing_upstream_work(self) -> None:
        """Ensure check_native_flag_pipes denies each pipeline a flag replaces."""
        for label, command in NATIVE_FLAG_PIPES_DENIED:
            with self.subTest(label):
                self.assertEqual(len(check_native_flag_pipes(parsed=parse(command=command))), 1)

    def test_allows_other_pipelines(self) -> None:
        """Ensure check_native_flag_pipes allows a pipeline no flag replaces."""
        for label, command in NATIVE_FLAG_PIPES_ALLOWED:
            with self.subTest(label):
                self.assertEqual(check_native_flag_pipes(parsed=parse(command=command)), [])

    def test_allows_mention_in_text(self) -> None:
        """Ensure check_native_flag_pipes allows a quoted or heredoc mention of the pipeline."""
        for command in (
            "echo 'gh api user | jq .login'",
            "cat > notes.md <<'EOF'\ngit log --oneline | head -20\nEOF",
        ):
            with self.subTest(command):
                self.assertEqual(check_native_flag_pipes(parsed=parse(command=command)), [])

    def test_denies_pipe_inside_substitution(self) -> None:
        """Ensure check_native_flag_pipes reads the pipeline a `$( ... )` runs."""
        command = 'login="$(gh api user | jq .login)"'
        self.assertEqual(len(check_native_flag_pipes(parsed=parse(command=command))), 1)


class BackgroundTrimTest(unittest.TestCase):
    """Test the `check_background_trim` function."""

    def test_denies_trimmed_background_command(self) -> None:
        """Ensure check_background_trim denies each background command a trim ends."""
        for label, command, run_in_background in BACKGROUND_TRIM_DENIED:
            with self.subTest(label):
                decisions = check_background_trim(
                    parsed=parse(command=command),
                    run_in_background=run_in_background,
                )
                self.assertEqual(len(decisions), 1)

    def test_allows_other_commands(self) -> None:
        """Ensure check_background_trim allows a foreground trim and an untrimmed background command."""
        for label, command, run_in_background in BACKGROUND_TRIM_ALLOWED:
            with self.subTest(label):
                decisions = check_background_trim(
                    parsed=parse(command=command),
                    run_in_background=run_in_background,
                )
                self.assertEqual(decisions, [])

    def test_allows_mention_in_text(self) -> None:
        """Ensure check_background_trim allows a quoted mention of a trim."""
        parsed = parse(command="echo 'make build | tail -40'")
        self.assertEqual(check_background_trim(parsed=parsed, run_in_background=True), [])

    def test_denies_trim_after_subshell(self) -> None:
        """Ensure check_background_trim denies a trim fed by a whole `( ... )`."""
        parsed = parse(command="(make clean; make build) | tail -40")
        self.assertEqual(len(check_background_trim(parsed=parsed, run_in_background=True)), 1)


if __name__ == "__main__":
    unittest.main()
