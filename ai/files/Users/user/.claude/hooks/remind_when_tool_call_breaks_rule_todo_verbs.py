"""
Decide which TODO lines an edit added lead with something other than a verb.

Import-only (no shebang, not executable): `remind_when_tool_call_breaks_rule.py`
is the hook that calls `todo_verb_reminder`.

A TODO is an action, so its first word should read as an instruction at a glance.
The check is a denylist, never an allowlist of verbs: it flags the openers that
are known to read as something else (a noun-first word, a number, a sentence
opener, a past or third-person form) and stays quiet on anything it can't judge.
"""

import os
import re
from difflib import SequenceMatcher
from typing import Any

from hook_payload import original_file

# Flag these leaders: each is a valid verb that reads as a noun first.
NOUN_FIRST_LEADERS = frozenset(
    {
        "baseline",
        "brief",
        "file",
        "mark",
        "plant",
        "surface",
    }
)

# Flag these openers: each starts a statement or a hedge, never an instruction.
STATEMENT_OPENERS = frozenset(
    {
        "a",
        "an",
        "currently",
        "if",
        "it",
        "maybe",
        "no",
        "only",
        "probably",
        "the",
        "this",
        "when",
    }
)

# Keep these verbs, whose imperative form ends like a past tense or a plural.
IMPERATIVES_WITH_INFLECTED_ENDINGS = frozenset(
    {
        "alias",
        "bring",
        "cling",
        "embed",
        "fling",
        "redistribute",
        "shed",
        "shred",
        "sling",
        "spring",
        "sting",
        "string",
        "swing",
        "wed",
        "wring",
    }
)

# Treat these basenames as todo files, whose top-level bullets are TODO entries.
TODO_FILE_NAMES = frozenset(
    {
        "TODO",
        "TODO.md",
        "tasks.md",
        "todo",
        "todo.md",
    }
)

# Match a TODO written in a code comment, with an optional `(name)` tag.
TODO_COMMENT_PATTERN = re.compile(r"(?:#|//|/\*|\*|--|;|<!--|%)\s*TODO(?:\([^)]*\))?:\s*(.*)$")

# Match a top-level bullet in a todo file, with an optional checkbox.
TODO_BULLET_PATTERN = re.compile(r"^[-*] (?:\[[ xX]\] )?(.*)$")

# Treat these characters as opening a string or a quoted mention.
QUOTE_CHARACTERS = (
    '"',
    "'",
    "`",
)

# Pull the first word: a run of letters, or the first non-space character when it isn't a letter.
FIRST_WORD_PATTERN = re.compile(r"[A-Za-z][A-Za-z'-]*|\S")

# Skip markdown wrapped around the first word (a link's `[`, bold, italics), which leaves the word itself a verb.
# A leading backtick stays: an identifier in code is never a verb.
LEADING_MARKUP_PATTERN = re.compile(r"^(?:\[|\*|_)+")


def added_lines(
    before: str,
    after: str,
) -> list[str]:
    """
    Returns the lines a line diff would mark as added.

    :param before: Text before the edit.
    :param after: Text after the edit.
    :return: Added lines in order.
    """
    old_lines = before.splitlines()
    new_lines = after.splitlines()
    added: list[str] = []
    for tag, _i1, _i2, j1, j2 in SequenceMatcher(a=old_lines, b=new_lines, autojunk=False).get_opcodes():
        if tag == "equal":
            continue
        added.extend(new_lines[j1:j2])

    return added


def is_todo_file(file_path: str) -> bool:
    """
    Returns whether the file is a todo list rather than code or prose.

    :param file_path: Path the edit landed in.
    :return: True for a todo list file name.
    """
    return os.path.basename(file_path) in TODO_FILE_NAMES


def is_inside_string(prefix: str) -> bool:
    """
    Returns whether the text before a marker leaves a string literal open.

    Walks the quotes in order, so a quote character inside another string (the
    apostrophe in `"it's"`) doesn't count, and skips a backslash-escaped one.

    :param prefix: The line up to the TODO marker.
    :return: True when a string is still open where the prefix ends.
    """
    open_quote: str | None = None
    escaped = False
    for character in prefix:
        if escaped:
            escaped = False
        elif character == "\\":
            escaped = True
        elif open_quote is None:
            if character in QUOTE_CHARACTERS:
                open_quote = character
        elif character == open_quote:
            open_quote = None

    return open_quote is not None


def todo_text(
    line: str,
    in_todo_file: bool,
) -> str | None:
    """
    Returns the TODO's text after its marker, or None when the line holds no TODO.

    A todo file's TODOs are its top-level bullets. Elsewhere a TODO lives in a
    code comment, never in markdown prose, where `TODO:` mostly shows up quoted
    in a rule about TODOs. A marker inside a string literal, or one whose text
    opens on a quote, is a TODO being quoted (a test fixture, a docstring), not
    one being written.

    :param line: One added line.
    :param in_todo_file: Whether the line sits in a todo list file.
    :return: The TODO's text, or None.
    """
    if in_todo_file:
        match = TODO_BULLET_PATTERN.match(line)
    else:
        match = TODO_COMMENT_PATTERN.search(line)

    if match is None:
        return None

    text = match.group(1).strip()
    if in_todo_file:
        return text
    elif is_inside_string(line[: match.start()]) or text.startswith(QUOTE_CHARACTERS):
        return None
    else:
        return text


def non_verb_reason(text: str) -> str | None:
    """
    Returns why a TODO's first word doesn't read as a verb, or None when it may.

    :param text: The TODO's text after its marker.
    :return: A short reason naming the first word, or None.
    """
    match = FIRST_WORD_PATTERN.match(LEADING_MARKUP_PATTERN.sub("", text))
    if match is None:
        return None

    word = match.group(0)
    lowered = word.lower()
    if not word[0].isalpha():
        reason = f"leads with `{word}` instead of a verb"
    elif lowered in NOUN_FIRST_LEADERS:
        reason = f"`{word}` reads as a noun first"
    elif lowered in STATEMENT_OPENERS:
        reason = f"`{word}` opens a statement, not an instruction"
    elif lowered in IMPERATIVES_WITH_INFLECTED_ENDINGS:
        reason = None
    elif len(lowered) > 4 and lowered.endswith("ing"):
        reason = f"`{word}` is an -ing form, not an imperative"
    elif len(lowered) > 3 and lowered.endswith("ed") and not lowered.endswith("eed"):
        reason = f"`{word}` is a past form, not an imperative"
    elif len(lowered) > 3 and lowered.endswith("s") and not lowered.endswith(("ss", "us", "is")):
        reason = f"`{word}` reads as a plural or third-person form, not an imperative"
    else:
        reason = None

    return reason


def flagged_todos(
    file_path: str,
    before: str,
    after: str,
) -> list[tuple[str, str]]:
    """
    Returns each TODO the edit added whose first word doesn't read as a verb.

    :param file_path: Path the edit landed in.
    :param before: Text before the edit (empty for a new file).
    :param after: Text after the edit.
    :return: Pairs of the added line and the reason it was flagged.
    """
    in_todo_file = is_todo_file(file_path)
    if not in_todo_file and file_path.endswith(".md"):
        return []

    flagged: list[tuple[str, str]] = []
    for line in added_lines(before, after):
        text = todo_text(line, in_todo_file=in_todo_file)
        if text is None:
            continue

        reason = non_verb_reason(text)
        if reason is not None:
            flagged.append((line.strip(), reason))

    return flagged


def build_reminder(
    file_path: str,
    flagged: list[tuple[str, str]],
) -> str:
    """
    Builds the reminder naming each flagged TODO and why.

    :param file_path: Path the edit landed in.
    :param flagged: Pairs of the added line and its reason.
    :return: Context text for Claude.
    """
    lines = [f"TODO first word: the edit to {file_path} added TODOs that don't lead with a verb:"]
    for line, reason in flagged:
        lines.append(f"- {reason}: {line}")

    lines.append(
        "Lead each TODO with a verb that reads as one at a glance (Add, Show, Fix, Move, Replace), "
        "and move timing, symptoms and baselines into a trailing parenthetical."
    )
    return "\n".join(lines)


def edit_texts(payload: dict[str, Any]) -> tuple[str, str, str] | None:
    """
    Returns the edited path and its text before and after, as far as the edit shows them.

    An Edit compares its old and new strings, so only the lines it touched count.
    A Write compares the file it overwrote, or nothing for a new file.

    :param payload: Hook payload.
    :return: Path, text before and text after, or None for any other tool.
    """
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return None

    file_path = tool_input.get("file_path")
    if not isinstance(file_path, str):
        return None

    tool_name = payload.get("tool_name")
    if tool_name == "Edit":
        old_string = tool_input.get("old_string")
        new_string = tool_input.get("new_string")
        if not isinstance(old_string, str) or not isinstance(new_string, str):
            return None

        return file_path, old_string, new_string
    elif tool_name == "Write":
        content = tool_input.get("content")
        if not isinstance(content, str):
            return None

        return file_path, original_file(payload=payload), content
    else:
        return None


def todo_verb_reminder(payload: dict[str, Any]) -> str | None:
    """
    Returns a reminder when an edit added a TODO that leads with a non-verb.

    :param payload: Hook payload.
    :return: Context text for Claude, or None to stay silent.
    """
    texts = edit_texts(payload)
    if texts is None:
        return None

    file_path, before, after = texts
    flagged = flagged_todos(file_path=file_path, before=before, after=after)
    if not flagged:
        return None

    return build_reminder(file_path=file_path, flagged=flagged)
