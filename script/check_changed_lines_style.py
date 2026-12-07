#!/usr/bin/env python3
"""
Check files against the style rules no formatter enforces, on every line.

Each rule set comes from a style guide (`ai/contexts/code-style.md`,
`ai/files/Users/user/.claude/styles/shell-style.md`). Every rule's backlog is
cleared, so any finding is new; clear a new rule's backlog before adding it.

Usage:
    check_changed_lines_style.py --rule-set=<name> <file>...
"""

import argparse
import sys
from collections.abc import Callable
from pathlib import Path

from style_rules_comments import find_comment_violations
from style_rules_findings import Finding
from style_rules_markdown_json import find_markdown_json_violations
from style_rules_python import find_python_violations
from style_rules_shell import find_shell_violations

RULE_SETS: dict[str, Callable[[list[str]], list[Finding]]] = {
    "comments-python": lambda lines: find_comment_violations(lines=lines, language="python"),
    "comments-shell": lambda lines: find_comment_violations(lines=lines, language="shell"),
    "markdown-json": lambda lines: find_markdown_json_violations(lines=lines),
    "python": lambda lines: find_python_violations(lines=lines),
    "shell": lambda lines: find_shell_violations(lines=lines),
}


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


def check_file(
    path: str,
    checker: Callable[[list[str]], list[Finding]],
) -> list[Finding]:
    """
    Returns every finding in `path`.

    :param path: File to check.
    :param checker: Rule set to run over the file's lines.
    :return: Findings to print, ordered by line.
    """
    try:
        text = Path(path).read_text(encoding="utf-8")
    except UnicodeDecodeError:
        print(f"{path}: skipped, not UTF-8", file=sys.stderr)
        return []
    lines = split_lines_as_git_does(text=text)
    return sorted(checker(lines), key=lambda finding: finding.first_line)


def main() -> int:
    """
    Runs one rule set over the named files and prints each finding.

    :return: Exit status: 1 when any finding was printed, else 0.
    """
    parser = argparse.ArgumentParser()
    parser.add_argument("--rule-set", choices=sorted(RULE_SETS), required=True)
    parser.add_argument("paths", nargs="*")
    args = parser.parse_args()
    checker = RULE_SETS[args.rule_set]
    found_any = False
    for path in args.paths:
        for finding in check_file(path=path, checker=checker):
            found_any = True
            print(f"{path}:{finding.first_line}: [{finding.rule}] {finding.message}")

    if found_any:
        return 1
    else:
        return 0


if __name__ == "__main__":
    sys.exit(main())
