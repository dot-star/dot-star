#!/usr/bin/env python3
"""
Tests for block_rule_breaking_tool_calls_shell_rules: which command spellings each rule stops.

Each `*_DENIED` and `*_ALLOWED` table holds one case per row, led by a label the
failure message shows. A `BUILD_FLAGS_DENIED` row ends on the installed build that rejects the flag.
"""

import unittest

from block_rule_breaking_tool_calls_parse import ParsedCommand
from block_rule_breaking_tool_calls_parse import parse_command
from block_rule_breaking_tool_calls_shell_rules import check_background_trim
from block_rule_breaking_tool_calls_shell_rules import check_build_flags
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

BUILD_FLAGS_DENIED = [
    ("date -j -f parses a date the BSD way", 'date -j -f "%Y-%m-%d" 2026-06-30 "+%A %b %e"', "GNU"),
    ("date -jf bundles the same flags into one cluster", 'date -jf "%Y-%m-%d" 2026-06-30', "GNU"),
    ("date -v adjusts the date the BSD way", 'date -u -v+1d "+%F"', "GNU"),
    ("stat -f takes a BSD format string", 'stat -f "%z" README.md', "GNU"),
    ("stat -Lf bundles the format flag into a cluster", "stat -Lf %z README.md", "GNU"),
    ("sed --quiet is a GNU long flag", 'sed --quiet "1,5p" file', "BSD"),
    ("awk --field-separator is a GNU long flag", 'awk --field-separator=, "{print \\$1}" file', "BSD"),
    ("xargs --max-args is a GNU long flag", "xargs --max-args=1 echo", "BSD"),
]

BUILD_FLAGS_ALLOWED = [
    ("date --date is the GNU spelling", 'date --date=2026-06-30 "+%A %b %e"'),
    ("date -d is the short GNU spelling", 'date -d "2026-06-30" +%F'),
    ("stat --format is the GNU spelling", 'stat --format="%s" README.md'),
    ("stat -f without a format string asks GNU for filesystem info", "stat -f /"),
    ("sed -n is the short flag both builds accept", 'sed -n "1,5p" file'),
    ("sed -i takes the BSD empty suffix", 'sed -i "" -e s/a/b/ file'),
    ("sed downstream of a pipe keeps its short flag", "git log --oneline | sed -n 1p"),
    ("git log --date is not the date command", 'git log --date=iso --pretty=format:"%ad %s"'),
    ("grep takes long flags on both builds", "grep --recursive --files-with-matches foo ."),
    ("a pattern holding the BSD flag letters is not a flag", "grep --recursive --files-with-matches jv ."),
    ("a word ending in date is not the date command", "echo updated -v"),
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


class BuildFlagsTest(unittest.TestCase):
    """Test the `check_build_flags` function."""

    def test_denies_flag_installed_build_rejects(self) -> None:
        """Ensure check_build_flags denies each flag the installed build has no spelling for."""
        for label, command, build in BUILD_FLAGS_DENIED:
            with self.subTest(label):
                decisions = check_build_flags(parsed=parse(command=command), read_build=lambda _tool, b=build: b)
                self.assertEqual(len(decisions), 1)

    def test_allows_flag_on_its_own_build(self) -> None:
        """Ensure check_build_flags allows the same flags once the other build is installed."""
        other_builds = {
            "BSD": "GNU",
            "GNU": "BSD",
        }
        for label, command, build in BUILD_FLAGS_DENIED:
            with self.subTest(label):
                other_build = other_builds[build]
                decisions = check_build_flags(parsed=parse(command=command), read_build=lambda _tool, b=other_build: b)
                self.assertEqual(decisions, [])

    def test_allows_flags_any_build_takes(self) -> None:
        """Ensure check_build_flags allows the remaining commands whichever build is installed."""
        for build in ("BSD", "GNU"):
            for label, command in BUILD_FLAGS_ALLOWED:
                with self.subTest(label, build=build):
                    decisions = check_build_flags(parsed=parse(command=command), read_build=lambda _tool, b=build: b)
                    self.assertEqual(decisions, [])

    def test_allows_mention_in_text(self) -> None:
        """Ensure check_build_flags allows a quoted mention of a flag."""
        parsed = parse(command="echo 'use sed --quiet here'")
        self.assertEqual(check_build_flags(parsed=parsed, read_build=lambda _tool: "BSD"), [])

    def test_denies_flag_inside_substitution(self) -> None:
        """Ensure check_build_flags reads the command a `$( ... )` runs."""
        parsed = parse(command='size="$(stat -f %z README.md)"')
        self.assertEqual(len(check_build_flags(parsed=parsed, read_build=lambda _tool: "GNU")), 1)

    def test_names_installed_build(self) -> None:
        """Ensure check_build_flags names the tool and both builds in its reason."""
        parsed = parse(command="xargs --max-args=1 echo")
        decision = check_build_flags(parsed=parsed, read_build=lambda _tool: "BSD")[0]
        self.assertIn("The xargs on this machine is the BSD build, not the GNU one", decision.reason)


if __name__ == "__main__":
    unittest.main()
