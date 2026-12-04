#!/usr/bin/env python3
"""
PreToolUse hook: deny a Write that creates a file whose name breaks the naming style.

Each entry in `NAME_CHECKS` enforces one rule from
`~/.claude/styles/file-naming-style.md` and describes the problem it finds, so a
new rule is one more function in that list. The global `pre-commit` check
`tools/version_control/check_new_file_names.py` runs the same list, so a file
made outside Claude is held to the same rules.

Only a new file is checked: rewriting an existing misnamed file is an edit to
it, and renaming it is its own cleanup.

Usage:
    Wired in settings.json as a PreToolUse hook with a Write matcher.
"""

import json
import os
import re
import sys
from collections.abc import Callable

# List the tokens that mark a file as a test.
TEST_TOKENS = frozenset(
    [
        "test",
        "tests",
    ]
)


def leads_with_test(file_name: str) -> bool:
    """
    Returns whether a file name puts `test` ahead of the subject it tests.

    Drops the extension, splits the rest on `_`, `-` and `.`, then flags `test`
    or `tests` as the first token with more after it. A token after `test`
    passes, since it names a part of that test family (`foo_test_cases.json`,
    `python-test-style.md`); a bare `test.sh` has no subject to put first.

    :param file_name: Base name of the file, extension included.
    :return: True when the first token is `test` or `tests` and another token follows.
    """
    stem, _extension = os.path.splitext(file_name)
    tokens = [token for token in re.split(pattern=r"[._-]", string=stem) if token]
    if len(tokens) < 2:
        return False
    elif tokens[0].lower() in TEST_TOKENS:
        return True

    return False


def suggest_name(file_name: str) -> str:
    """
    Returns the name with its leading `test` moved behind the subject.

    :param file_name: Base name that leads with `test`.
    :return: Suggested name, e.g. `billing_test.py` for `test_billing.py`.
    """
    match = re.match(pattern=r"(tests?)([_-])(.+?)(\.[^.]*)?$", string=file_name, flags=re.IGNORECASE)
    if match is None:
        return file_name

    test_token, separator, subject, extension = match.groups()
    return f"{subject}{separator}{test_token}{extension or ''}"


def describe_test_first_name(file_name: str) -> str | None:
    """
    Returns why a name that leads with `test` breaks the style, or None when it doesn't.

    A test names its subject first so it sorts beside the file it tests and the
    bare name stays reserved for the behavior.

    :param file_name: Base name of the file, extension included.
    :return: The problem and the name to use instead, or None.
    """
    if not leads_with_test(file_name=file_name):
        return None

    suggested = suggest_name(file_name=file_name)
    return f'leads with "test"; name the subject first, even when sibling files use a test_ prefix: "{suggested}"'


# List every naming rule; each returns a problem description or None.
NAME_CHECKS: list[Callable[[str], str | None]] = [
    describe_test_first_name,
]


def find_name_problems(file_name: str) -> list[str]:
    """
    Returns the problem each naming rule finds in a file name.

    :param file_name: Base name of the file, extension included.
    :return: One description per broken rule, empty when the name passes them all.
    """
    problems = []
    for check in NAME_CHECKS:
        problem = check(file_name)
        if problem is not None:
            problems.append(problem)

    return problems


def build_deny(
    file_name: str,
    problems: list[str],
) -> dict[str, dict[str, str]]:
    """
    Builds the deny decision naming the file and each rule it breaks.

    :param file_name: Base name of the file.
    :param problems: Descriptions from find_name_problems, at least one.
    :return: Hook output object ready to serialize to stdout.
    """
    reason = f'File name "{file_name}" {"; ".join(problems)}. See ~/.claude/styles/file-naming-style.md.'
    return {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }
    }


def main() -> None:
    """Read the hook payload on stdin and print a deny decision for a misnamed new file."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        # Fall through to the normal permission flow when stdin is not valid JSON.
        return

    if not isinstance(payload, dict) or payload.get("tool_name") != "Write":
        return

    tool_input = payload.get("tool_input") or {}
    if not isinstance(tool_input, dict):
        return

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str) or os.path.exists(file_path):
        return

    file_name = os.path.basename(file_path)
    problems = find_name_problems(file_name=file_name)
    if not problems:
        # Print nothing so the write falls through to the normal permission flow.
        return

    json.dump(
        build_deny(file_name=file_name, problems=problems),
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
