#!/usr/bin/env python3
"""
Check files against the style rules no formatter enforces.

Each rule set comes from a style guide (`ai/contexts/code-style.md`,
`ai/files/Users/user/.claude/styles/shell-style.md`). A rule whose backlog is
cleared reports every line of a file. A rule with a backlog left reports only
findings touching an added line, so code that predates it never blocks a
commit; the touched-code-self-heals principle ratchets it as edits come through.

Added lines come from the staged diff, or from the range pre-commit names in
`PRE_COMMIT_FROM_REF`/`PRE_COMMIT_TO_REF` when it runs with `--from-ref`.
A run needing them with neither fails rather than passing files it never read.

Usage:
    check_changed_lines_style.py --rule-set=<name> [--all-lines] <file>...

    --all-lines  Report every finding in each file, added or not, to size the
                 existing backlog.
"""

import argparse
import os
import re
import subprocess
import sys
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from style_rules_comments import CAP_RULE
from style_rules_comments import GAP_RULE
from style_rules_comments import find_comment_violations
from style_rules_findings import Finding
from style_rules_markdown_json import RULE as MARKDOWN_JSON_RULE
from style_rules_markdown_json import find_markdown_json_violations
from style_rules_python import DEFAULT_RULE
from style_rules_python import ONE_PER_LINE_RULE
from style_rules_python import find_python_violations
from style_rules_shell import CURL_RULE
from style_rules_shell import LOCAL_RULE
from style_rules_shell import ONE_LINER_RULE
from style_rules_shell import find_shell_violations


@dataclass(frozen=True)
class RuleSet:
    """Represents one rule set: the checker that runs it and every rule id it can report."""

    checker: Callable[[list[str]], list[Finding]]
    rules: frozenset[str]


RULE_SETS: dict[str, RuleSet] = {
    "comments-python": RuleSet(
        checker=lambda lines: find_comment_violations(lines=lines, language="python"),
        rules=frozenset(
            {
                CAP_RULE,
                GAP_RULE,
            }
        ),
    ),
    "comments-shell": RuleSet(
        checker=lambda lines: find_comment_violations(lines=lines, language="shell"),
        rules=frozenset(
            {
                CAP_RULE,
                GAP_RULE,
            }
        ),
    ),
    "markdown-json": RuleSet(
        checker=lambda lines: find_markdown_json_violations(lines=lines),
        rules=frozenset(
            {
                MARKDOWN_JSON_RULE,
            }
        ),
    ),
    "python": RuleSet(
        checker=lambda lines: find_python_violations(lines=lines),
        rules=frozenset(
            {
                DEFAULT_RULE,
                ONE_PER_LINE_RULE,
            }
        ),
    ),
    "shell": RuleSet(
        checker=lambda lines: find_shell_violations(lines=lines),
        rules=frozenset(
            {
                CURL_RULE,
                LOCAL_RULE,
                ONE_LINER_RULE,
            }
        ),
    ),
}

# Report these rules on every line of a file: the repo holds no hit of theirs, so any finding is new.
# Leave out a rule whose backlog stands; it reports only added lines.
FULL_FILE_RULES = frozenset(
    {
        CAP_RULE,
        DEFAULT_RULE,
        GAP_RULE,
        LOCAL_RULE,
        MARKDOWN_JSON_RULE,
        ONE_LINER_RULE,
        ONE_PER_LINE_RULE,
    }
)

HUNK_HEADER = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")


def parse_added_lines(
    diff: str,
) -> set[int]:
    """
    Returns the new-file line numbers a zero-context unified diff adds.

    :param diff: Output of `git diff --unified=0` for one file.
    :return: 1-based line numbers in the new version of the file.
    """
    added: set[int] = set()
    for line in diff.splitlines():
        match = HUNK_HEADER.match(line)
        if match is None:
            continue
        start = int(match.group(1))
        count = 1 if match.group(2) is None else int(match.group(2))
        added.update(range(start, start + count))
    return added


def split_lines_as_git_does(
    text: str,
) -> list[str]:
    """
    Returns `text` split on newlines alone, so line numbers match the ones git's diff reports.

    `str.splitlines()` also breaks on form feeds and Unicode line separators,
    which would shift every later line against the diff's numbering.

    :param text: A file's contents.
    :return: Its lines, without a trailing empty entry for a final newline.
    """
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return lines


def has_ref_range() -> bool:
    """
    Returns whether pre-commit named a ref range to read added lines from.

    :return: True when both `PRE_COMMIT_FROM_REF` and `PRE_COMMIT_TO_REF` are set.
    """
    from_ref = os.environ.get("PRE_COMMIT_FROM_REF", "")
    to_ref = os.environ.get("PRE_COMMIT_TO_REF", "")
    return bool(from_ref) and bool(to_ref)


def read_diff(
    path: str,
) -> str:
    """
    Returns the zero-context diff of `path` in the commit under check.

    :param path: Repo-relative path pre-commit passed in.
    :return: The staged diff, or the named ref range's diff.
    """
    if has_ref_range():
        revision_args = [f"{os.environ['PRE_COMMIT_FROM_REF']}...{os.environ['PRE_COMMIT_TO_REF']}"]
    else:
        revision_args = ["--cached"]
    return subprocess.run(
        ["git", "diff", "--no-color", "--no-ext-diff", "--unified=0", *revision_args, "--", path],
        capture_output=True,
        check=True,
        text=True,
    ).stdout


def read_added_lines(
    path: str,
) -> set[int]:
    """
    Returns the lines of `path` the commit under check adds.

    :param path: Repo-relative path pre-commit passed in.
    :return: 1-based line numbers added by the staged diff or the named ref range.
    """
    return parse_added_lines(diff=read_diff(path=path))


def changed_lines_rules(
    rule_set: RuleSet,
) -> frozenset[str]:
    """
    Returns the rules in a rule set that report only on added lines.

    :param rule_set: The rule set to run.
    :return: Its rule ids outside `FULL_FILE_RULES`.
    """
    return rule_set.rules - FULL_FILE_RULES


def lacks_added_lines_source(
    paths: list[str],
) -> bool:
    """
    Returns whether no line of `paths` could count as added, so a pass would check nothing.

    An `--all-files` run outside a commit (CI, a manual run) stages nothing,
    which would otherwise pass every file unread.

    :param paths: Files pre-commit passed in.
    :return: True when there is no ref range and none of the files has a staged diff.
    """
    if not paths or has_ref_range():
        return False

    for path in paths:
        if read_diff(path=path):
            return False

    return True


def check_file(
    path: str,
    checker: Callable[[list[str]], list[Finding]],
    all_lines: bool,
    full_file_only: bool,
) -> list[Finding]:
    """
    Returns the findings in `path` worth reporting.

    :param path: File to check.
    :param checker: Rule set to run over the file's lines.
    :param all_lines: True reports every finding; False keeps a changed-lines rule's only where it touches an added line.
    :param full_file_only: True drops every changed-lines finding, for a run with no added lines to judge them by.
    :return: Findings to print, ordered by line.
    """
    try:
        text = Path(path).read_text(encoding="utf-8")
    except UnicodeDecodeError:
        print(f"{path}: skipped, not UTF-8", file=sys.stderr)
        return []
    lines = split_lines_as_git_does(text=text)
    findings = checker(lines)
    if all_lines:
        return findings

    kept: list[Finding] = []
    pending: list[Finding] = []
    for finding in findings:
        if finding.rule in FULL_FILE_RULES:
            kept.append(finding)
        elif full_file_only:
            continue
        else:
            pending.append(finding)

    if pending:
        added = read_added_lines(path=path)
        for finding in pending:
            if finding.touches(line_numbers=added):
                kept.append(finding)

    kept.sort(key=lambda finding: finding.first_line)
    return kept


def main() -> int:
    """
    Runs one rule set over the named files and prints each finding.

    :return: Exit status: 2 when a changed-lines rule had no added lines to judge, 1 when any finding was printed, else 0.
    """
    parser = argparse.ArgumentParser()
    parser.add_argument("--rule-set", choices=sorted(RULE_SETS), required=True)
    parser.add_argument("--all-lines", action="store_true")
    parser.add_argument("paths", nargs="*")
    args = parser.parse_args()
    rule_set = RULE_SETS[args.rule_set]
    pending_rules = changed_lines_rules(rule_set=rule_set)
    if args.all_lines:
        missing_source = False
    elif pending_rules:
        missing_source = lacks_added_lines_source(paths=args.paths)
    else:
        missing_source = False

    found_any = False
    for path in args.paths:
        for finding in check_file(
            path=path,
            checker=rule_set.checker,
            all_lines=args.all_lines,
            full_file_only=missing_source,
        ):
            found_any = True
            print(f"{path}:{finding.first_line}: [{finding.rule}] {finding.message}")

    if missing_source:
        named = ", ".join(f'"{rule}"' for rule in sorted(pending_rules))
        print(
            f"Nothing staged and no ref range, so {named} checked nothing."
            ' Run pre-commit with "--from-ref" and "--to-ref", or pass "--all-lines".',
            file=sys.stderr,
        )
        return 2
    elif found_any:
        return 1
    else:
        return 0


if __name__ == "__main__":
    sys.exit(main())
