#!/usr/bin/env python3
"""
Fails when a pre-commit hook runs a test suite without clearing git's hook variables.

A commit hook inherits `GIT_DIR` and friends, so a suite's scratch `git init`
can reach the real repo and turn it bare. `script/run_test_without_outer_git_env.sh`
clears them, so every hook whose entry runs a `*_test` file or `unittest` has
to start with it.

    Usage:
        python3 script/check_test_hooks_clear_git_env.py [<config>]

    Example:
        python3 script/check_test_hooks_clear_git_env.py .pre-commit-config.yaml
"""

import re
import sys
from typing import Any

WRAPPER = "bash script/run_test_without_outer_git_env.sh"
TEST_ENTRY_PATTERN = re.compile(r"_test\.(py|sh)\b|\bunittest\b")


def find_unwrapped_test_hooks(config: dict[str, Any]) -> list[str]:
    """
    Returns the ids of hooks that run a test suite without the wrapper.

    :param config: Parsed pre-commit config (e.g. `{"repos": [{"hooks": [...]}]}`).
    :return: Hook ids in config order, empty when every test hook is wrapped.
    """
    unwrapped: list[str] = []
    for repo in config.get("repos", []):
        for hook in repo.get("hooks", []):
            entry = hook.get("entry", "")
            if not TEST_ENTRY_PATTERN.search(entry):
                continue
            if entry.split()[:2] == WRAPPER.split():
                continue
            unwrapped.append(hook["id"])
    return unwrapped


def main(argv: list[str]) -> int:
    """
    Reports every unwrapped test hook in the config.

    :param argv: Command-line arguments; the optional first one names the config.
    :return: 1 when any test hook skips the wrapper, else 0.
    """
    # Import here, so the tests' `unittest discover` loads this module on a Python without PyYAML.
    import yaml

    path = argv[1] if len(argv) > 1 else ".pre-commit-config.yaml"
    with open(path) as file:
        config = yaml.safe_load(file)

    unwrapped = find_unwrapped_test_hooks(config=config)
    for hook_id in unwrapped:
        print(f'{path}: hook "{hook_id}" runs a test suite; start its entry with `{WRAPPER}`.', file=sys.stderr)

    if unwrapped:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
