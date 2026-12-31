#!/usr/bin/env python3
"""
Tests for block_rule_breaking_tool_calls: which tool calls each rule stops.

Covers the parser (heredocs and quotes stay data), each rule in the pure rules
module, and the stdin/stdout decision contract the hook exposes to Claude Code,
transcript reading included.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from dataclasses import replace
from typing import Any
from unittest.mock import patch

from block_rule_breaking_tool_calls_parse import Redirect
from block_rule_breaking_tool_calls_parse import parse_command
from block_rule_breaking_tool_calls_rules import SessionContext
from block_rule_breaking_tool_calls_rules import ToolCall
from block_rule_breaking_tool_calls_rules import decide_bash
from block_rule_breaking_tool_calls_rules import decide_file_write
from block_rule_breaking_tool_calls_rules import find_text_problems
from block_rule_breaking_tool_calls_rules import paths_filled_by_command
from block_rule_breaking_tool_calls_rules import repo_name
from block_rule_breaking_tool_calls_rules import touched_paths_from_tool_calls

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "block_rule_breaking_tool_calls.py")

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"

REPO = "/repo"


def make_context(
    touched_paths: frozenset[str],
    last_prompt: str | None,
    skills_since_prompt: frozenset[str],
    has_transcript: bool,
    type_prefix_allowed: bool,
) -> SessionContext:
    """
    Builds a session context rooted at the fake repo.

    :param touched_paths: Absolute paths the session touched (e.g. `/repo/a.py`).
    :param last_prompt: Last prompt the user typed, or None.
    :param skills_since_prompt: Skills run since that prompt (e.g. `commit`).
    :param has_transcript: Whether the hook could read a transcript.
    :param type_prefix_allowed: Whether the repo opts into type-prefixed subjects.
    :return: The context.
    """
    return SessionContext(
        cwd=REPO,
        session_id=SESSION_ID,
        has_transcript=has_transcript,
        touched_paths=touched_paths,
        handed_over_paths=frozenset(),
        last_prompt=last_prompt,
        skills_since_prompt=skills_since_prompt,
        type_prefix_allowed=type_prefix_allowed,
        local_branches=frozenset(),
        remote_repos=frozenset(),
    )


PLAIN_CONTEXT = make_context(
    touched_paths=frozenset(["/repo/edited.py"]),
    last_prompt="fix the bug",
    skills_since_prompt=frozenset(),
    has_transcript=True,
    type_prefix_allowed=False,
)


def verdict_for(
    command: str,
    context: SessionContext,
) -> str | None:
    """
    Returns the verdict `decide_bash` reaches, or None.

    :param command: Bash command to judge.
    :param context: Session context.
    :return: `deny`, `ask` or None.
    """
    decision = decide_bash(command=command, context=context)
    return None if decision is None else decision.verdict


class ParseCommandTest(unittest.TestCase):
    """Test the `parse_command` function."""

    def test_splits_on_separators(self) -> None:
        """Ensure parse_command splits a chain into its simple commands."""
        parsed = parse_command(command="git status && git log; ls | head")
        assert parsed is not None
        self.assertEqual(
            [simple.words for simple in parsed.commands],
            [("git", "status"), ("git", "log"), ("ls",), ("head",)],
        )

    def test_keeps_quoted_separators_in_one_word(self) -> None:
        """Ensure parse_command keeps a quoted `;` inside its word."""
        parsed = parse_command(command='git commit -m "Fix a; cd b"')
        assert parsed is not None
        self.assertEqual(parsed.commands[0].words, ("git", "commit", "-m", "Fix a; cd b"))

    def test_pulls_heredoc_body_out_as_data(self) -> None:
        """Ensure parse_command keeps a heredoc body's commands out of the command list."""
        parsed = parse_command(command="cat > notes.md <<'EOF'\ncd /tmp && rm -rf x\nEOF\necho done")
        assert parsed is not None
        self.assertEqual([simple.words for simple in parsed.commands], [("cat",), ("echo", "done")])
        self.assertEqual(parsed.heredoc_bodies, ("cd /tmp && rm -rf x\n",))
        self.assertEqual(parsed.commands[0].redirects, (Redirect(operator=">", target="notes.md"),))

    def test_reads_heredoc_inside_quoted_substitution(self) -> None:
        """Ensure parse_command reads a heredoc nested in `"$(cat <<'EOF' ... )"` with quotes in its body."""
        command = 'git commit -m "$(cat <<\'EOF\'\nAdd "quoted" bit )\nEOF\n)"'
        parsed = parse_command(command=command)
        assert parsed is not None
        self.assertEqual(len(parsed.commands), 1)
        self.assertEqual(parsed.heredoc_bodies, ('Add "quoted" bit )\n',))

    def test_marks_commands_feeding_a_pipe(self) -> None:
        """Ensure parse_command marks only a command whose output a `|` hands on."""
        parsed = parse_command(command="a | b || c && d; (e; f) | g")
        assert parsed is not None
        piped: list[str] = []
        for simple in parsed.commands:
            if simple.pipes_into_next:
                piped.append(simple.words[0])

        self.assertEqual(piped, ["a", "f"])

    def test_parses_substitution_bodies(self) -> None:
        """Ensure parse_command parses each `$( ... )` and backtick body, nested ones inside their parent."""
        parsed = parse_command(command='x="$(a | b $(c))"; echo `d`')
        assert parsed is not None
        first, second = parsed.substitutions
        self.assertEqual(first.commands[0].words, ("a",))
        self.assertEqual(first.commands[1].words, ("b", "$(c)"))
        self.assertEqual(first.substitutions[0].commands[0].words, ("c",))
        self.assertEqual(second.commands[0].words, ("d",))

    def test_returns_none_for_unclosed_quote(self) -> None:
        """Ensure parse_command returns None when a quote never closes."""
        self.assertIsNone(parse_command(command="echo 'open"))

    def test_folds_descriptor_into_redirect(self) -> None:
        """Ensure parse_command reads `2>` as one redirect rather than a `2` word."""
        parsed = parse_command(command="make 2> /tmp/err")
        assert parsed is not None
        self.assertEqual(parsed.commands[0].words, ("make",))
        self.assertEqual(parsed.commands[0].redirects, (Redirect(operator=">", target="/tmp/err"),))


class LeadingCdTest(unittest.TestCase):
    """Test the leading `cd` rule."""

    def test_reminds_on_leading_cd(self) -> None:
        """Ensure decide_bash only reminds about a command line opening with `cd`, never denies it."""
        self.assertEqual(verdict_for(command="cd /other && git status", context=PLAIN_CONTEXT), "remind")

    def test_lets_stronger_rule_win_over_reminder(self) -> None:
        """Ensure decide_bash still denies a blanket `git add` behind a leading `cd`."""
        self.assertEqual(verdict_for(command="cd /other && git add -A", context=PLAIN_CONTEXT), "deny")

    def test_allows_cd_later_in_chain(self) -> None:
        """Ensure decide_bash allows a `cd` that isn't the first command."""
        self.assertIsNone(verdict_for(command="git status && cd /other", context=PLAIN_CONTEXT))

    def test_allows_cd_ahead_of_cwd_bound_alias(self) -> None:
        """Ensure decide_bash allows `cd <worktree> && wtd`, since `wtd` takes no path."""
        self.assertIsNone(verdict_for(command="cd /repo/.claude/worktrees/foo && wtd", context=PLAIN_CONTEXT))

    def test_allows_cd_inside_heredoc(self) -> None:
        """Ensure decide_bash ignores `cd` written inside a heredoc body."""
        self.assertIsNone(verdict_for(command="cat <<'EOF'\ncd /x\nEOF", context=PLAIN_CONTEXT))


class ChmodTest(unittest.TestCase):
    """Test the aliased `chmod` rule."""

    def test_denies_numeric_mode(self) -> None:
        """Ensure decide_bash denies `chmod 600 file`, which the alias swallows."""
        self.assertEqual(verdict_for(command="chmod 600 file", context=PLAIN_CONTEXT), "deny")

    def test_denies_symbolic_mode_without_leading_sign(self) -> None:
        """Ensure decide_bash denies `chmod u+x file`, which the alias also swallows."""
        self.assertEqual(verdict_for(command="chmod u+x file", context=PLAIN_CONTEXT), "deny")

    def test_allows_forms_reaching_real_chmod(self) -> None:
        """Ensure decide_bash allows `chmod +x`, `\\chmod` and `command chmod`."""
        for command in ("chmod +x run.sh", "\\chmod 600 file", "command chmod 600 file", "chmod -R 755 dir"):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=PLAIN_CONTEXT))


class GitAddTest(unittest.TestCase):
    """Test the `git add` rule."""

    def test_denies_blanket_forms(self) -> None:
        """Ensure decide_bash denies every `git add` form that stages unnamed paths."""
        for command in ("git add -A", "git add --all", "git add .", "git add -u", "git add -Av", "git add --update"):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_denies_cwd_or_parent_as_pathspec(self) -> None:
        """Ensure decide_bash denies `git add` naming the cwd or a directory above it."""
        for command in ("git add ..", "git add /repo", "git add -- ./", "git stage -A"):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_denies_pathspec_from_file(self) -> None:
        """Ensure decide_bash denies `--pathspec-from-file`, whose paths the hook can't see."""
        for command in ("git add --pathspec-from-file=list.txt", "git add --pathspec-from-file list.txt"):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_asks_for_directory_holding_touched_file(self) -> None:
        """Ensure decide_bash asks about a directory, which may hold the user's edits beside the session's."""
        context = make_context(
            touched_paths=frozenset(["/repo/sub/edited.py"]),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertEqual(verdict_for(command="git add sub", context=context), "ask")

    def test_sees_through_keywords_and_wrappers(self) -> None:
        """Ensure decide_bash finds `git add -A` behind shell keywords and wrappers."""
        for command in (
            "if true; then git add -A; fi",
            "env FOO=1 git add -A",
            "nohup git add -A",
            "sudo -u me git add -A",
            "! git add .",
        ):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_allows_wrapper_alone(self) -> None:
        """Ensure decide_bash handles a wrapper with no program after it."""
        self.assertIsNone(verdict_for(command="env", context=PLAIN_CONTEXT))

    def test_keeps_subshell_cd_inside_subshell(self) -> None:
        """Ensure decide_bash drops a `cd` made inside `( ... )` once the subshell ends."""
        context = make_context(
            touched_paths=frozenset(["/repo/edited.py"]),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertIsNone(
            verdict_for(command="git status && (cd /other && make) && git add edited.py", context=context)
        )

    def test_counts_write_earlier_in_chain(self) -> None:
        """Ensure decide_bash allows `git add` of a file an earlier command in the same chain wrote."""
        command = 'F=conf.json && jq . "$F" > /tmp/claude/1234567/new.json && mv /tmp/claude/1234567/new.json "$F" && git add -- "$F"'
        self.assertIsNone(verdict_for(command=command, context=PLAIN_CONTEXT))

    def test_still_asks_when_chain_only_reads(self) -> None:
        """Ensure decide_bash never lets a read earlier in the chain vouch for a path."""
        self.assertEqual(verdict_for(command="cat other.py && git add -- other.py", context=PLAIN_CONTEXT), "ask")

    def test_allows_touched_path(self) -> None:
        """Ensure decide_bash allows `git add` of a path the session edited."""
        self.assertIsNone(verdict_for(command="git add -- edited.py", context=PLAIN_CONTEXT))

    def test_asks_for_untouched_path(self) -> None:
        """Ensure decide_bash asks before staging a path the session never touched."""
        self.assertEqual(verdict_for(command="git add -- other.py", context=PLAIN_CONTEXT), "ask")

    def test_allows_handed_over_path(self) -> None:
        """Ensure decide_bash allows `git add` of a path a `ca` prompt handed the session."""
        context = replace(PLAIN_CONTEXT, handed_over_paths=frozenset(["/repo/pending.py"]))
        self.assertIsNone(verdict_for(command="git add -- pending.py", context=context))

    def test_asks_for_path_edited_after_handover(self) -> None:
        """Ensure decide_bash still asks about a path that wasn't pending when the `ca` prompt arrived."""
        context = replace(PLAIN_CONTEXT, handed_over_paths=frozenset(["/repo/pending.py"]))
        self.assertEqual(verdict_for(command="git add -- pending.py later.py", context=context), "ask")

    def test_resolves_paths_against_dash_c(self) -> None:
        """Ensure decide_bash resolves `git -C dir add` paths inside that dir."""
        context = make_context(
            touched_paths=frozenset(["/repo/sub/edited.py"]),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertIsNone(verdict_for(command="git -C sub add edited.py", context=context))

    def test_allows_sweeping_flag_scoped_to_touched_paths(self) -> None:
        """Ensure decide_bash allows `git add -A <path>`, which stages only the named path."""
        self.assertIsNone(verdict_for(command="git add -A edited.py", context=PLAIN_CONTEXT))

    def test_follows_cd_earlier_in_chain(self) -> None:
        """Ensure decide_bash resolves `git add` paths against a `cd` earlier in the chain."""
        context = make_context(
            touched_paths=frozenset(["/other/edited.py"]),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertIsNone(verdict_for(command="git status && cd /other && git add edited.py", context=context))

    def test_exempts_scratch_repo_under_tmp(self) -> None:
        """Ensure decide_bash leaves `git add` alone in a scratch repo under `/tmp`."""
        self.assertIsNone(verdict_for(command="git -C /tmp/claude/1234567/repo add -A", context=PLAIN_CONTEXT))

    def test_expands_variable_assigned_in_chain(self) -> None:
        """Ensure decide_bash follows `cd "$T"` to a scratch repo assigned earlier in the chain."""
        command = 'T="/tmp/claude/1234567/repo"; cd /repo && cd "$T" && git add -A'
        self.assertIsNone(verdict_for(command=command, context=PLAIN_CONTEXT))

    def test_skips_paths_it_cannot_resolve(self) -> None:
        """Ensure decide_bash doesn't ask about a path built from a variable."""
        self.assertIsNone(verdict_for(command='git add "$file"', context=PLAIN_CONTEXT))

    def test_skips_touch_check_without_transcript(self) -> None:
        """Ensure decide_bash leaves `git add` alone when no transcript was readable."""
        context = make_context(
            touched_paths=frozenset(),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            has_transcript=False,
            type_prefix_allowed=False,
        )
        self.assertIsNone(verdict_for(command="git add other.py", context=context))


class TouchedPathsTest(unittest.TestCase):
    """Test the `touched_paths_from_tool_calls` function."""

    def test_counts_edits_and_written_files(self) -> None:
        """Ensure touched_paths_from_tool_calls counts Edit targets and files Bash commands write."""
        calls = [
            ToolCall(name="Edit", tool_input={"file_path": "/repo/a.py"}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": "git mv old.sh new.sh"}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": "sed -i '' 's/x/y/' conf.ini"}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": "echo hi > out.txt"}, cwd=REPO),
        ]
        self.assertTrue(
            frozenset(["/repo/a.py", "/repo/old.sh", "/repo/new.sh", "/repo/conf.ini", "/repo/out.txt"])
            <= touched_paths_from_tool_calls(calls=calls)
        )

    def test_counts_paths_a_command_only_names(self) -> None:
        """Ensure touched_paths_from_tool_calls counts a path a command names without a write the hook can see."""
        script = "F=/repo/mod.lua; python3 - \"$F\" <<'EOF'\nimport sys\nprint(sys.argv[1])\nEOF"
        calls = [
            ToolCall(name="Bash", tool_input={"command": script}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": "cat notes.md && git diff -- b.py"}, cwd=REPO),
        ]
        self.assertTrue(
            frozenset(["/repo/mod.lua", "/repo/notes.md", "/repo/b.py"]) <= touched_paths_from_tool_calls(calls=calls)
        )

    def test_skips_options_and_unresolved_words(self) -> None:
        """Ensure touched_paths_from_tool_calls never counts an option or a word holding an unknown variable."""
        calls = [ToolCall(name="Bash", tool_input={"command": 'grep --count x "$file"'}, cwd=REPO)]
        self.assertNotIn("/repo/--count", touched_paths_from_tool_calls(calls=calls))
        self.assertNotIn("/repo/$file", touched_paths_from_tool_calls(calls=calls))

    def test_counts_files_an_inline_script_writes(self) -> None:
        """Ensure touched_paths_from_tool_calls counts the file literals of a heredoc or `-c` script that writes."""
        heredoc = (
            "cd sub && python3 - <<'EOF'\nimport pathlib\np = pathlib.Path('mod.lua')\np.write_text(p.read_text())\nEOF"
        )
        inline = "node -e \"require('fs').writeFileSync('/repo/out.json', '{}')\""
        calls = [
            ToolCall(name="Bash", tool_input={"command": heredoc}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": inline}, cwd=REPO),
        ]
        self.assertTrue(
            frozenset(["/repo/sub/mod.lua", "/repo/out.json"]) <= touched_paths_from_tool_calls(calls=calls)
        )

    def test_skips_literals_of_inline_scripts_that_only_read(self) -> None:
        """Ensure touched_paths_from_tool_calls skips the literals of a read-only script and of a heredoc fed to a script file."""
        reader = "python3 - <<'EOF'\nprint(open('notes.md').read())\nEOF"
        fed = "python3 tool.py <<'EOF'\nopen('data.txt').write('x')\nEOF"
        calls = [
            ToolCall(name="Bash", tool_input={"command": reader}, cwd=REPO),
            ToolCall(name="Bash", tool_input={"command": fed}, cwd=REPO),
        ]
        self.assertTrue(touched_paths_from_tool_calls(calls=calls).isdisjoint(["/repo/notes.md", "/repo/data.txt"]))

    def test_resolves_against_each_calls_cwd(self) -> None:
        """Ensure touched_paths_from_tool_calls resolves a relative path against the cwd of its own call."""
        calls = [ToolCall(name="Bash", tool_input={"command": "touch new.py"}, cwd="/other")]
        self.assertIn("/other/new.py", touched_paths_from_tool_calls(calls=calls))


class FilledPathsTest(unittest.TestCase):
    """Test the `paths_filled_by_command` function."""

    def test_counts_redirects_and_in_place_edits(self) -> None:
        """Ensure paths_filled_by_command returns a heredoc redirect target and an in-place `sed` file."""
        command = "cat > check.yaml <<'EOF'\nname: x\nEOF\nsed -i '' 's/a/b/' /other/run.sh"
        self.assertEqual(
            paths_filled_by_command(command=command, cwd=REPO),
            frozenset(
                [
                    "/other/run.sh",
                    "/repo/check.yaml",
                ]
            ),
        )

    def test_counts_copy_destination_alone(self) -> None:
        """Ensure paths_filled_by_command returns the destination of `cp`, never its source."""
        self.assertEqual(
            paths_filled_by_command(command="cp source.py copy.py", cwd=REPO),
            frozenset(["/repo/copy.py"]),
        )

    def test_counts_files_an_inline_script_writes(self) -> None:
        """Ensure paths_filled_by_command returns the file an inline Python script writes."""
        command = "python3 - <<'EOF'\nopen('tool.py', 'w').write('x')\nEOF"
        self.assertEqual(
            paths_filled_by_command(command=command, cwd=REPO),
            frozenset(["/repo/tool.py"]),
        )

    def test_skips_commands_that_put_no_content_in_a_file(self) -> None:
        """Ensure paths_filled_by_command skips `rm`, `chmod`, `git checkout`, a read-only `sed` and `2>&1`."""
        command = "rm a.py && chmod +x b.sh && git checkout c.py && sed 's/a/b/' d.py && make 2>&1"
        self.assertEqual(paths_filled_by_command(command=command, cwd=REPO), frozenset())


class CommitMessageTest(unittest.TestCase):
    """Test the commit and PR text rules."""

    def test_allows_clean_subject(self) -> None:
        """Ensure decide_bash allows a commit whose subject keeps the style."""
        self.assertIsNone(verdict_for(command='git commit -m "Add retry cap"', context=PLAIN_CONTEXT))

    def test_denies_each_style_break(self) -> None:
        """Ensure decide_bash denies a subject breaking each commit-style rule."""
        for subject in (
            "Add cap \u2014 finally",
            "Add retry cap.",
            "feat: add cap",
            "Fix: cap",
            "Surface the cap",
            "Stop token leak",
        ):
            with self.subTest(subject=subject):
                self.assertEqual(verdict_for(command=f'git commit -m "{subject}"', context=PLAIN_CONTEXT), "deny")

    def test_allows_mark_done(self) -> None:
        """Ensure decide_bash allows the `Mark <todo> done` exception."""
        self.assertIsNone(verdict_for(command='git commit -m "Mark cache todo done"', context=PLAIN_CONTEXT))

    def test_reads_heredoc_message(self) -> None:
        """Ensure decide_bash reads a `$(cat <<'EOF' ... )` message, trailer included."""
        command = "git commit -m \"$(cat <<'EOF'\nAdd cap\n\nCo-Authored-By: Claude <x@y>\nEOF\n)\""
        self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_reads_file_from_stdin_heredoc(self) -> None:
        """Ensure decide_bash reads `git commit -F -` fed by a heredoc."""
        self.assertEqual(verdict_for(command="git commit -F - <<'EOF'\nfeat: x\nEOF", context=PLAIN_CONTEXT), "deny")

    def test_skips_message_it_cannot_read(self) -> None:
        """Ensure decide_bash leaves a message built from a variable alone."""
        self.assertIsNone(verdict_for(command='git commit -m "$subject."', context=PLAIN_CONTEXT))

    def test_denies_claude_trailer_only(self) -> None:
        """Ensure decide_bash denies a Claude co-author trailer, inline or via `--trailer`, but not a human one."""
        for command in (
            'git commit -m "Add cap" -m "Co-Authored-By: Claude <noreply@anthropic.com>"',
            'git commit -m "Add cap" --trailer "Co-authored-by: Claude <noreply@anthropic.com>"',
        ):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

        human = 'git commit -m "Add cap" -m "Co-authored-by: Pat <pat@example.com>"'
        self.assertIsNone(verdict_for(command=human, context=PLAIN_CONTEXT))

    def test_reads_pr_title_past_repo_flag(self) -> None:
        """Ensure decide_bash reads a PR title behind a `-R` flag and a `--body-file=` form."""
        command = "gh -R me/repo pr create --title 'feat: cap' --body-file=- <<'EOF'\nbody\nEOF"
        self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_denies_pr_title(self) -> None:
        """Ensure decide_bash denies a `gh pr create` title breaking the style."""
        command = 'gh pr create --title "fix: thing" --body "Body"'
        self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_quotes_offending_text(self) -> None:
        """Ensure find_text_problems quotes the characters that break each rule."""
        problems = find_text_problems(
            subject="chore(x): Clean up.",
            text="chore(x): Clean up.",
            type_prefix_allowed=False,
        )
        self.assertTrue(any("`chore(x):`" in problem for problem in problems))
        self.assertTrue(any("period" in problem for problem in problems))

    def test_allows_type_prefix_where_repo_opts_in(self) -> None:
        """Ensure decide_bash lets a type prefix through only where the repo opts in, still checking the rest."""
        context = make_context(
            touched_paths=frozenset(["/repo/edited.py"]),
            last_prompt="fix the bug",
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=True,
        )
        for command in (
            'git commit -m "Fix: Add retry cap"',
            'gh pr create --title "Fix(EN-123): Add retry cap" --body "Body"',
        ):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=context))

        self.assertEqual(verdict_for(command='git commit -m "Fix: Add retry cap."', context=context), "deny")


class CommitSkillTest(unittest.TestCase):
    """Test the commit-skill rule."""

    def test_denies_raw_commit_after_bare_c(self) -> None:
        """Ensure decide_bash denies a raw commit right after a bare `c`."""
        context = make_context(
            touched_paths=frozenset(),
            last_prompt="c",
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertEqual(verdict_for(command='git commit -m "Add cap"', context=context), "deny")

    def test_allows_commit_after_skill(self) -> None:
        """Ensure decide_bash allows the commit once the commit skill ran."""
        context = make_context(
            touched_paths=frozenset(),
            last_prompt="c",
            skills_since_prompt=frozenset(["commit"]),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertIsNone(verdict_for(command='git commit -m "Add cap"', context=context))

    def test_allows_numbered_pick(self) -> None:
        """Ensure decide_bash allows a commit after `c2`, which already picked the subject."""
        context = make_context(
            touched_paths=frozenset(),
            last_prompt="c2",
            skills_since_prompt=frozenset(),
            has_transcript=True,
            type_prefix_allowed=False,
        )
        self.assertIsNone(verdict_for(command='git commit -m "Add cap"', context=context))


class PrHeadTest(unittest.TestCase):
    """Test the `gh pr create --head` rule."""

    CONTEXT = replace(
        PLAIN_CONTEXT,
        local_branches=frozenset(["main", "worktree-foo"]),
        remote_repos=frozenset(["owner/repo"]),
    )

    def test_denies_head_without_local_branch(self) -> None:
        """Ensure decide_bash denies a `--head` naming no local branch, in each way of typing it."""
        for command in (
            "gh pr create --head foo",
            "gh pr create --head=foo",
            "gh pr create -H foo",
            "gh pr create --head owner:foo",
            "gh pr create --repo owner/repo --head foo",
            "gh pr create -R https://github.com/Owner/Repo --head foo",
            "git push origin 1234567:refs/heads/foo && gh pr create --head foo",
        ):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=self.CONTEXT), "deny")

    def test_allows_head_with_local_branch(self) -> None:
        """Ensure decide_bash allows a `--head` naming a local branch, checked out or not."""
        for command in (
            "gh pr create --head worktree-foo",
            "gh pr create --head owner:worktree-foo",
            "gh pr create --title 'Add foo'",
        ):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=self.CONTEXT))

    def test_counts_branch_made_earlier_in_chain(self) -> None:
        """Ensure decide_bash allows a `--head` naming a branch the same command creates or renames first."""
        for command in (
            "git switch --create foo && gh pr create --head foo",
            "git switch -c foo main && gh pr create --head foo",
            "git checkout -b foo && gh pr create --head foo",
            "git branch foo && gh pr create --head foo",
            "git branch --move worktree-foo foo && gh pr create --head foo",
        ):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=self.CONTEXT))

    def test_still_denies_when_chain_makes_no_such_branch(self) -> None:
        """Ensure decide_bash denies a `--head` when the same command only switches to, lists or deletes branches."""
        for command in (
            "git switch foo; gh pr create --head foo",
            "git branch --list foo; gh pr create --head foo",
            "git branch --delete foo; gh pr create --head foo",
            "git switch --create bar && gh pr create --head foo",
        ):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=self.CONTEXT), "deny")

    def test_skips_head_it_cannot_judge(self) -> None:
        """Ensure decide_bash skips a variable head, another repo or directory and a checkout it couldn't read."""
        for command in (
            'gh pr create --head "$branch"',
            "gh pr create --repo owner/other --head foo",
            "git status && cd /other && gh pr create --head foo",
            "gh pr list --head foo",
        ):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=self.CONTEXT))

        self.assertIsNone(verdict_for(command="gh pr create --head foo", context=PLAIN_CONTEXT))


class RepoNameTest(unittest.TestCase):
    """Test the `repo_name` function."""

    def test_reads_each_way_of_naming_a_repo(self) -> None:
        """Ensure repo_name returns the same `owner/repo` for a URL, a `gh` name and an SSH remote."""
        for text in (
            "Owner/Repo",
            "github.com/owner/repo",
            "https://github.com/owner/repo.git",
            "https://github.com/owner/repo/",
            "git@github.com:owner/repo.git",
        ):
            with self.subTest(text=text):
                self.assertEqual(repo_name(text=text), "owner/repo")


class PublicPushTest(unittest.TestCase):
    """Test the `public` upstream rule."""

    def test_denies_upstream_on_public(self) -> None:
        """Ensure decide_bash denies setting upstream tracking on the `public` remote."""
        for command in ("git push -u public master", "git push --set-upstream public", "git branch -u public/master"):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_skips_push_option_values(self) -> None:
        """Ensure decide_bash never reads a push option's value as the remote."""
        self.assertIsNone(verdict_for(command="git push -o public -u origin main", context=PLAIN_CONTEXT))
        self.assertEqual(verdict_for(command="git push -o ci.skip -u public main", context=PLAIN_CONTEXT), "deny")

    def test_allows_plain_push_and_origin_upstream(self) -> None:
        """Ensure decide_bash allows `git push public` and `-u` on another remote."""
        for command in ("git push public", "git push -u origin feature"):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=PLAIN_CONTEXT))


class TempPathTest(unittest.TestCase):
    """Test the temp-path rule."""

    def test_denies_stray_redirect_and_tee(self) -> None:
        """Ensure decide_bash denies a redirect or `tee` into `/tmp` outside the session dir."""
        for command in (
            "ls > /tmp/out.txt",
            "make 2>> /private/tmp/log",
            "echo x | tee -a /tmp/x",
            "ls > /tmp/claude/loose.txt",
        ):
            with self.subTest(command=command):
                self.assertEqual(verdict_for(command=command, context=PLAIN_CONTEXT), "deny")

    def test_checks_ampersand_redirect_to_file(self) -> None:
        """Ensure decide_bash checks `>& file` but not a descriptor copy like `2>&1`."""
        self.assertEqual(verdict_for(command="make >& /tmp/build.log", context=PLAIN_CONTEXT), "deny")
        self.assertIsNone(verdict_for(command="make 2>&1", context=PLAIN_CONTEXT))

    def test_allows_session_dirs(self) -> None:
        """Ensure decide_bash allows the session dir, its prune mark, the scratchpad and /dev/null."""
        for command in (
            "ls > /tmp/claude/1234567/out.txt",
            f"ls > /tmp/claude/{SESSION_ID}/out.txt",
            "ls > /tmp/claude/abcdef1/hook-test-fixture.txt",
            f"ls > /private/tmp/claude-501/-repo/{SESSION_ID}/scratchpad/x",
            "ls > /dev/null 2>&1",
        ):
            with self.subTest(command=command):
                self.assertIsNone(verdict_for(command=command, context=PLAIN_CONTEXT))

    def test_checks_write_targets(self) -> None:
        """Ensure decide_file_write denies a stray temp file and allows the prune mark."""
        self.assertIsNotNone(decide_file_write(file_path="/tmp/notes.md", context=PLAIN_CONTEXT))
        self.assertIsNone(decide_file_write(file_path=f"/tmp/claude/prune_marks/{SESSION_ID}", context=PLAIN_CONTEXT))
        self.assertIsNone(decide_file_write(file_path="/repo/notes.md", context=PLAIN_CONTEXT))


class HookContractTest(unittest.TestCase):
    """Test the stdin/stdout contract of the hook script."""

    def run_hook(
        self,
        payload: dict[str, Any],
    ) -> str:
        """
        Runs the hook script on a payload and returns its stdout.

        :param payload: Hook event payload.
        :return: Everything the hook printed.
        """
        completed = subprocess.run(
            [sys.executable, HOOK_PATH],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        )
        return completed.stdout

    def test_prints_nothing_for_a_clean_command(self) -> None:
        """Ensure the hook prints nothing for a command no rule touches."""
        output = self.run_hook(
            payload={
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "git status"},
                "tool_name": "Bash",
            }
        )
        self.assertEqual(output, "")

    def test_denies_shell_rule_break(self) -> None:
        """Ensure the hook denies a command only the shell rules catch."""
        output = self.run_hook(
            payload={
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "git log --oneline | head -20"},
                "tool_name": "Bash",
            }
        )
        self.assertEqual(json.loads(output)["hookSpecificOutput"]["permissionDecision"], "deny")

    def test_reads_background_flag_from_payload(self) -> None:
        """Ensure the hook denies a trimmed command only when the call runs in the background."""
        for run_in_background, denied in ((True, True), (False, False)):
            with self.subTest(run_in_background=run_in_background):
                output = self.run_hook(
                    payload={
                        "cwd": REPO,
                        "session_id": SESSION_ID,
                        "tool_input": {
                            "command": "make build | tail -40",
                            "run_in_background": run_in_background,
                        },
                        "tool_name": "Bash",
                    }
                )
                self.assertEqual('"permissionDecision":"deny"' in output, denied)

    def test_reads_build_from_version_banner(self) -> None:
        """Ensure the hook denies a GNU flag only when the tool's banner doesn't name GNU."""
        directory = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, directory)
        sed_path = os.path.join(directory, "sed")
        payload = {
            "cwd": REPO,
            "session_id": SESSION_ID,
            "tool_input": {"command": "sed --quiet 5p notes.txt"},
            "tool_name": "Bash",
        }
        path_with_fake_sed = directory + os.pathsep + os.environ["PATH"]
        for banner, denied in (("sed (GNU sed) 4.9", False), ("sed: illegal option", True)):
            with self.subTest(banner):
                with open(sed_path, "w", encoding="utf-8") as fake_sed:
                    fake_sed.write(f"#!/bin/sh\necho '{banner}'\n")
                os.chmod(sed_path, 0o755)

                with patch.dict(os.environ, {"PATH": path_with_fake_sed}):
                    output = self.run_hook(payload=payload)

                self.assertEqual('"permissionDecision":"deny"' in output, denied)

    def test_reminds_without_permission_decision(self) -> None:
        """Ensure the hook passes a leading-`cd` reminder as context alone, leaving any prompt in place."""
        output = self.run_hook(
            payload={
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "cd /other && git status"},
                "tool_name": "Bash",
            }
        )
        hook_output = json.loads(output)["hookSpecificOutput"]
        self.assertNotIn("permissionDecision", hook_output)
        self.assertEqual(hook_output["hookEventName"], "PreToolUse")
        self.assertIn("absolute path", hook_output["additionalContext"])

    def test_reads_touched_paths_from_transcript(self) -> None:
        """Ensure the hook allows `git add` of a path an earlier Edit in the transcript touched."""
        entries = [
            {"message": {"content": "fix it", "role": "user"}, "type": "user"},
            {
                "message": {
                    "content": [{"input": {"file_path": "/repo/a.py"}, "name": "Edit", "type": "tool_use"}],
                    "role": "assistant",
                },
                "type": "assistant",
            },
        ]
        with tempfile.NamedTemporaryFile(mode="w", suffix=".jsonl", delete=False) as transcript:
            transcript.write("\n".join(json.dumps(entry) for entry in entries))

        try:
            payload = {
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "git add a.py b.py"},
                "tool_name": "Bash",
                "transcript_path": transcript.name,
            }
            decision = json.loads(self.run_hook(payload=payload))["hookSpecificOutput"]
        finally:
            os.unlink(transcript.name)

        self.assertEqual(decision["permissionDecision"], "ask")
        self.assertIn("`b.py`", decision["permissionDecisionReason"])
        self.assertNotIn("`a.py`", decision["permissionDecisionReason"])

    def test_counts_subagent_edits(self) -> None:
        """Ensure the hook counts edits from a subagent transcript, whose entries are all sidechain."""
        entries = [
            {"isSidechain": True, "message": {"content": "brief", "role": "user"}, "type": "user"},
            {
                "isSidechain": True,
                "message": {
                    "content": [{"input": {"file_path": "/repo/a.py"}, "name": "Write", "type": "tool_use"}],
                    "role": "assistant",
                },
                "type": "assistant",
            },
        ]
        with tempfile.NamedTemporaryFile(mode="w", suffix=".jsonl", delete=False) as transcript:
            transcript.write("\n".join(json.dumps(entry) for entry in entries))

        try:
            payload = {
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "git add -- a.py"},
                "tool_name": "Bash",
                "transcript_path": transcript.name,
            }
            output = self.run_hook(payload=payload)
        finally:
            os.unlink(transcript.name)

        self.assertEqual(output, "")

    def test_counts_fork_edits_when_payload_names_parent_transcript(self) -> None:
        """Ensure the hook reads a subagent's own transcript when its call carries the parent's path and an agent id."""
        parent_entries = [{"message": {"content": "tidy the module", "role": "user"}, "type": "user"}]
        agent_entries = [
            {
                "isSidechain": True,
                "message": {
                    "content": [{"input": {"file_path": "/repo/a.py"}, "name": "Edit", "type": "tool_use"}],
                    "role": "assistant",
                },
                "type": "assistant",
            },
        ]
        directory = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, directory)
        parent_path = os.path.join(directory, f"{SESSION_ID}.jsonl")
        agent_path = os.path.join(directory, SESSION_ID, "subagents", "agent-a1234567890abcdef.jsonl")
        os.makedirs(os.path.dirname(agent_path))
        for path, entries in ((parent_path, parent_entries), (agent_path, agent_entries)):
            with open(path, "w") as transcript:
                transcript.write("\n".join(json.dumps(entry) for entry in entries))

        payload = {
            "agent_id": "a1234567890abcdef",
            "cwd": REPO,
            "session_id": SESSION_ID,
            "tool_input": {"command": "git add -- a.py"},
            "tool_name": "Bash",
            "transcript_path": parent_path,
        }
        self.assertEqual(self.run_hook(payload=payload), "")

    def test_reads_past_injected_turns_for_the_last_prompt(self) -> None:
        """Ensure a task notification after a bare `c` never stands in as the last prompt."""
        entries = [
            {"message": {"content": "c", "role": "user"}, "type": "user"},
            {
                "message": {
                    "content": "<task-notification>\n<task-id>bfoo1</task-id>\n<status>completed</status>\n</task-notification>",
                    "role": "user",
                },
                "type": "user",
            },
        ]
        with tempfile.NamedTemporaryFile(mode="w", suffix=".jsonl", delete=False) as transcript:
            transcript.write("\n".join(json.dumps(entry) for entry in entries))

        try:
            payload = {
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": "git commit -m 'Fix login redirect'"},
                "tool_name": "Bash",
                "transcript_path": transcript.name,
            }
            decision = json.loads(self.run_hook(payload=payload))["hookSpecificOutput"]
        finally:
            os.unlink(transcript.name)

        self.assertEqual(decision["permissionDecision"], "deny")

    def test_skips_in_flight_call(self) -> None:
        """Ensure the hook never lets the in-flight call, already in the transcript, vouch for its own paths."""
        # The write comes after the `git add`, so only the transcript copy of this call could vouch for it.
        command = "git add b.py && touch b.py"
        entries = [
            {"message": {"content": "fix it", "role": "user"}, "type": "user"},
            {
                "cwd": REPO,
                "message": {
                    "content": [
                        {"id": "toolu_1234", "input": {"command": command}, "name": "Bash", "type": "tool_use"}
                    ],
                    "role": "assistant",
                },
                "type": "assistant",
            },
        ]
        with tempfile.NamedTemporaryFile(mode="w", suffix=".jsonl", delete=False) as transcript:
            transcript.write("\n".join(json.dumps(entry) for entry in entries))

        try:
            payload = {
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"command": command},
                "tool_name": "Bash",
                "tool_use_id": "toolu_1234",
                "transcript_path": transcript.name,
            }
            decision = json.loads(self.run_hook(payload=payload))["hookSpecificOutput"]
        finally:
            os.unlink(transcript.name)

        self.assertEqual(decision["permissionDecision"], "ask")

    def test_blocks_first_code_write_through_bash_once(self) -> None:
        """Ensure the hook denies a session's first Bash write into a code file with code-style.md, then lets the next through."""
        style_session_id = "12345678-90ab-cdef-1234-567890abcdee"
        style_marker = f"/tmp/claude/style_guide_reads/{style_session_id}"
        if os.path.exists(style_marker):
            os.unlink(style_marker)

        payload = {
            "cwd": REPO,
            "session_id": style_session_id,
            "tool_input": {"command": "cat > check.yaml <<'EOF'\nname: x\nEOF"},
            "tool_name": "Bash",
        }

        first_decision = json.loads(self.run_hook(payload=payload))["hookSpecificOutput"]
        self.addCleanup(os.unlink, style_marker)
        second_output = self.run_hook(payload=payload)

        self.assertEqual(first_decision["permissionDecision"], "deny")
        self.assertIn("/repo/check.yaml", first_decision["permissionDecisionReason"])
        self.assertIn("# Code style", first_decision["permissionDecisionReason"])
        self.assertEqual(second_output, "")

    def test_reads_local_branches_from_checkout(self) -> None:
        """Ensure the hook denies a `--head` the checkout has no branch for and allows one it has."""
        directory = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, directory)
        for arguments in (
            ["init", "--quiet", "--initial-branch=worktree-foo"],
            ["remote", "add", "origin", "git@github.com:owner/repo.git"],
            [
                "-c",
                "user.name=Foo",
                "-c",
                "user.email=foo@localhost",
                "-c",
                "core.hooksPath=/dev/null",
                "commit",
                "--quiet",
                "--allow-empty",
                "--message=Add foo",
            ],
        ):
            subprocess.run(["git", "-C", directory, *arguments], check=True)

        payload = {
            "cwd": directory,
            "session_id": SESSION_ID,
            "tool_input": {"command": "gh pr create --repo owner/repo --head foo"},
            "tool_name": "Bash",
        }
        decision = json.loads(self.run_hook(payload=payload))["hookSpecificOutput"]
        self.assertEqual(decision["permissionDecision"], "deny")
        self.assertIn('"foo"', decision["permissionDecisionReason"])

        payload["tool_input"] = {"command": "gh pr create --repo owner/repo --head worktree-foo"}
        self.assertEqual(self.run_hook(payload=payload), "")

    def test_denies_stray_write(self) -> None:
        """Ensure the hook denies a Write to a stray temp path."""
        output = self.run_hook(
            payload={
                "cwd": REPO,
                "session_id": SESSION_ID,
                "tool_input": {"content": "x", "file_path": "/tmp/notes.md"},
                "tool_name": "Write",
            }
        )
        self.assertEqual(json.loads(output)["hookSpecificOutput"]["permissionDecision"], "deny")


if __name__ == "__main__":
    unittest.main()
