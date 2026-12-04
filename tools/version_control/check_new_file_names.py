#!/usr/bin/env python3
"""
Block a commit that adds or renames a file to a name breaking the naming style.

Runs in every repo as a global `pre-commit` hook that `script/post_install.sh`
sets, so a misnamed file made by any route (an editor, `git mv`, a script) is
caught, not only one Claude writes. The rules live in the Claude `PreToolUse`
hook's `NAME_CHECKS`, so both enforce one list.

Only added and renamed paths are checked: a commit editing an existing
misnamed file passes, since renaming it is its own cleanup.

Run: python3 tools/version_control/check_new_file_names.py
"""

import importlib.util
import os
import subprocess
import sys
import tempfile

# Load the name check from the Claude hook by path, since its folder isn't a package on sys.path.
HOOK_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    "ai",
    "files",
    "Users",
    "user",
    ".claude",
    "hooks",
    "block_misnamed_new_file.py",
)
hook_spec = importlib.util.spec_from_file_location(name="block_misnamed_new_file", location=HOOK_PATH)
assert hook_spec is not None and hook_spec.loader is not None
hook = importlib.util.module_from_spec(spec=hook_spec)
hook_spec.loader.exec_module(module=hook)


def is_scratch_repo(repo_root: str) -> bool:
    """
    Returns whether the repo sits under the temp dir, where tests commit fixture files.

    :param repo_root: Absolute path of the repo's top level.
    :return: True when the repo lives under the resolved temp dir.
    """
    temp_root = os.path.realpath(tempfile.gettempdir())
    return os.path.realpath(repo_root).startswith(temp_root + os.sep)


def list_new_paths() -> list[str]:
    """
    Returns the staged paths the commit adds or renames into place.

    :return: Repo-relative paths, the new name for a rename.
    """
    output = subprocess.run(
        [
            "git",
            "diff",
            "--cached",
            "--name-only",
            "--diff-filter=AR",
            "-z",
        ],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return [path for path in output.split("\0") if path]


def main() -> int:
    """Report each naming problem in the new paths and fail the commit when any turns up."""
    repo_root = subprocess.run(
        [
            "git",
            "rev-parse",
            "--show-toplevel",
        ],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    if is_scratch_repo(repo_root=repo_root):
        return 0

    fails = 0
    for path in list_new_paths():
        for problem in hook.find_name_problems(file_name=os.path.basename(path)):
            fails += 1
            print(f'"{path}" {problem}.', file=sys.stderr)

    if fails > 0:
        print("See ~/.claude/styles/file-naming-style.md.", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
