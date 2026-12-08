"""
Decide which prompts hand a session the checkout's pending edits, and where those paths are saved.

Import-only: `record_pending_paths_when_commit_all_requested.py` writes the
saved list and `block_rule_breaking_tool_calls.py` reads it, so both build
the same path from here.
"""

from pathlib import Path
from pathlib import PurePosixPath

from claude_session_dir import claude_session_dir

# Accept these opening words as handing the session every pending edit to commit (`ca nw`).
COMMIT_ALL_WORDS = frozenset(
    [
        "ca",
    ]
)

# Read these porcelain status letters as a rename or copy, whose record carries the original path too.
RENAME_OR_COPY_LETTERS = frozenset(
    [
        "C",
        "R",
    ]
)


def asks_to_commit_all(prompt: str) -> bool:
    """
    Returns whether a prompt hands the session every pending edit to commit.

    :param prompt: Prompt the user typed (e.g. `ca nw`).
    :return: True when the prompt opens on a commit-all word.
    """
    words = prompt.split()
    if not words:
        return False

    return words[0].lower() in COMMIT_ALL_WORDS


def handed_over_paths_file(session_id: str) -> Path | None:
    """
    Returns the file listing the paths handed to a session, or None without a session dir.

    :param session_id: Raw session id from the hook payload.
    :return: The file path, whether or not it exists yet.
    """
    session_dir = claude_session_dir(session_id=session_id)
    if session_dir is None:
        return None

    return session_dir / "handed_over_paths"


def paths_from_porcelain(output: str) -> list[str]:
    """
    Returns every path `git status --porcelain -z` lists, both sides of a rename included.

    :param output: Raw output, records separated by NUL (e.g. `R  new.py\\0old.py\\0`).
    :return: Paths relative to the repository root, in listed order.
    """
    tokens = output.split("\0")
    paths: list[str] = []
    index = 0
    while index < len(tokens):
        record = tokens[index]
        index += 1
        if len(record) < 4:
            continue

        paths.append(record[3:])
        if record[0] in RENAME_OR_COPY_LETTERS or record[1] in RENAME_OR_COPY_LETTERS:
            paths.append(tokens[index])
            index += 1

    return paths


def repository_root(
    cwd: str,
    prefix: str,
) -> PurePosixPath:
    """
    Returns the repository root spelled the way the session's cwd spells it.

    Built from the cwd rather than `git rev-parse --show-toplevel`, which resolves
    symlinks: the staging check compares against cwd-based paths, so a symlinked
    checkout (`~/.dot-star`) would never match the resolved spelling.

    :param cwd: Session cwd from the hook payload.
    :param prefix: Output of `git rev-parse --show-prefix` (e.g. `sub/dir/`, or empty at the root).
    :return: The root directory.
    """
    root = PurePosixPath(cwd)
    for _ in PurePosixPath(prefix).parts:
        root = root.parent

    return root
