"""
Decide whether an edit lands in the main checkout the session should have left alone.

Import-only (no shebang, not executable): `ask_when_edit_skips_worktree.py` is
the hook that gathers the git state and prints the decision.

The rule this backs (`~/.claude/CLAUDE.md`, Workflow) keeps the session's own
repo's main checkout free for parallel work: edits go in a worktree unless a
prompt waived it with `nw`/`nwt`, or the edit is a dot-star Hammerspoon module
while the main checkout holds no pending edits but the session's own. Another
repo's files get edited in place by design, so only the session's own repo is
guarded.
"""

import os
import re
from dataclasses import dataclass
from typing import Any

# Match the waiver as a standalone token anywhere in a prompt; casing is unreliable in dictation.
# A trailing period ends a sentence (`edit it in place, nw.`), unless it opens an extension (`nw.py`).
WAIVER_PATTERN = re.compile(r"(?<![\w/.-])nwt?(?![\w/-]|\.\w)", re.IGNORECASE)

# Read a prompt this short as a follow-up (`c`, `p bg`, `refix`) that keeps its request's waiver; a longer one opens a new request.
FOLLOW_UP_MAX_WORDS = 6

# Count these tools' `file_path` as files the session itself edited.
EDITING_TOOLS = frozenset(
    {
        "Edit",
        "NotebookEdit",
        "Write",
    }
)

# Porcelain status codes whose entry carries a second path, the one it was renamed or copied from.
TWO_PATH_STATUS_CODES = frozenset(
    {
        "C",
        "R",
    }
)

# Treat edits under this repo-relative prefix as Hammerspoon modules.
HAMMERSPOON_PREFIX = "tools/hammerspoon/"


@dataclass(frozen=True)
class Checkout:
    """Where a path sits in git: its repository and the checkout holding it."""

    common_dir: str
    git_dir: str
    top_level: str


def is_waived(prompts: list[str]) -> bool:
    """
    Returns whether the current request carried the `nw`/`nwt` waiver.

    The current request is the latest prompt long enough to open one, plus the
    short follow-ups typed after it. A waiver anywhere in that span counts.

    :param prompts: Prompts the user typed this session, oldest first.
    :return: True when a waiver appeared in the current request.
    """
    for prompt in reversed(prompts):
        if WAIVER_PATTERN.search(prompt):
            return True
        elif not is_follow_up(prompt=prompt):
            return False

    return False


def is_follow_up(prompt: str) -> bool:
    """
    Returns whether a prompt is short enough to read as a follow-up rather than a new request.

    :param prompt: One prompt the user typed.
    :return: True for a reply of a few words.
    """
    return len(prompt.split()) <= FOLLOW_UP_MAX_WORDS


def edited_paths(uses: list[dict[str, Any]]) -> set[str]:
    """
    Returns the files the session's own edit calls touched.

    :param uses: Tool calls from the transcript, each with `name` and `input`.
    :return: Resolved absolute paths.
    """
    paths: set[str] = set()
    for use in uses:
        if use.get("name") not in EDITING_TOOLS:
            continue

        tool_input = use.get("input")
        if not isinstance(tool_input, dict):
            continue

        file_path = tool_input.get("file_path")
        if isinstance(file_path, str) and os.path.isabs(file_path):
            paths.add(os.path.realpath(file_path))

    return paths


def porcelain_paths(
    output: str,
    top_level: str,
) -> list[str]:
    """
    Returns every path `git status --porcelain -z` lists, as absolute paths.

    :param output: The command's NUL-separated output.
    :param top_level: Checkout root the paths are relative to.
    :return: The paths, a rename's origin included.
    """
    fields = output.split("\0")
    paths: list[str] = []
    index = 0
    while index < len(fields):
        field = fields[index]
        index += 1
        if len(field) < 4:
            continue

        paths.append(os.path.join(top_level, field[3:]))
        if TWO_PATH_STATUS_CODES & set(field[:2]) and index < len(fields):
            paths.append(os.path.join(top_level, fields[index]))
            index += 1

    return paths


def has_foreign_edits(
    pending: list[str] | None,
    own_edits: set[str],
) -> bool:
    """
    Returns whether a checkout holds pending edits the session didn't make.

    The session's own earlier edits don't count, so a second Hammerspoon edit
    isn't blocked by the first one's still-uncommitted change.

    :param pending: Absolute paths with pending changes, or None when git couldn't say.
    :param own_edits: Resolved paths the session itself edited.
    :return: True when anything pending is someone else's, or when git couldn't say.
    """
    if pending is None:
        return True

    for path in pending:
        if path not in own_edits:
            return True

    return False


def is_hammerspoon_path(
    target: Checkout,
    file_path: str,
) -> bool:
    """
    Returns whether the edited file is a Hammerspoon module in its checkout.

    :param target: Checkout holding the edited file.
    :param file_path: Absolute, resolved path of the edited file.
    :return: True under the checkout's `tools/hammerspoon/`.
    """
    prefix = target.top_level.rstrip("/") + "/" + HAMMERSPOON_PREFIX
    return file_path.startswith(prefix)


def ask_reason(
    target: Checkout | None,
    session: Checkout | None,
    file_path: str,
    waived: bool,
    main_checkout_dirty: bool,
) -> str | None:
    """
    Returns why the edit needs a confirmation, or None when it may go ahead.

    :param target: Checkout holding the edited file, or None outside git.
    :param session: Checkout the session runs in, or None outside git.
    :param file_path: Absolute, resolved path of the edited file.
    :param waived: Whether the current request carried `nw`/`nwt`.
    :param main_checkout_dirty: Whether the target checkout has pending edits.
    :return: The reason to ask, or None.
    """
    if target is None or session is None:
        return None
    elif target.common_dir != session.common_dir:
        # Allow another repo's files, which the rules edit in place on purpose.
        return None
    elif target.git_dir != target.common_dir:
        # Allow a linked worktree, which is where edits belong.
        return None
    elif waived:
        return None
    elif is_hammerspoon_path(target, file_path) and not main_checkout_dirty:
        # Allow a Hammerspoon module while the main checkout is clean, since Hammerspoon loads from it.
        return None
    elif session.git_dir != session.common_dir:
        return (
            f"This edit lands in the main checkout ({target.top_level}) while the session works in "
            f"a worktree ({session.top_level}). Edit the worktree's copy instead, or confirm the main "
            "checkout is meant."
        )
    else:
        return (
            f"This edit lands in the main checkout ({target.top_level}) and no prompt waived the "
            "worktree with `nw`/`nwt`. Enter a worktree first (EnterWorktree), or confirm the main "
            "checkout is meant."
        )
