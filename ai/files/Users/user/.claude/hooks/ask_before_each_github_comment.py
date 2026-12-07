#!/usr/bin/env python3
"""
PreToolUse hook: make every GitHub comment post wait for its own approval.

Reads the hook event JSON on stdin. A Bash command that posts one GitHub
comment and nothing else gets an `ask` decision whose reason spells out where
the comment goes and the exact text it carries, so the prompt shows what is
about to go out. A command that posts several comments, or chains a post with
anything else, gets denied with a note to send each post as its own call.

The per-call shape is the point. A permission rule fires once per Bash call,
so four replies chained into one command go out on a single approval, and auto
mode may approve the call without asking at all. Splitting every post into its
own call is what turns one approval into one comment.

A post is any of:
    - `gh pr comment`, `gh pr review` or `gh issue comment`.
    - `gh api` writing (a field, an `--input` body or a non-GET method) to a
      REST path under `/comments`, `/replies` or `/reviews`.
    - `gh api graphql` sending a mutation that names a comment, review or reply.

Anything else falls through to the normal permission flow.

Usage:
    Wired in settings.json as a PreToolUse hook with a Bash matcher.
"""

import json
import re
import shlex
import sys
from pathlib import Path

# Split the command into its separate commands on these characters. Count a
# newline, since a multi-line command runs each line as its own command, and a
# subshell parenthesis, since `$(...)` runs a command whose output the approval
# prompt can't show.
SEPARATOR_CHARACTERS = ";&|\n()"

# Name each `gh` subcommand that posts its body as a comment.
POSTING_SUBCOMMANDS = frozenset(
    [
        ("issue", "comment"),
        ("pr", "comment"),
        ("pr", "review"),
    ]
)

# Name each REST path segment that holds comments, replies or reviews.
COMMENT_PATH_SEGMENTS = frozenset(
    [
        "comments",
        "replies",
        "reviews",
    ]
)

# Name each `gh api` flag that sends a request field.
FIELD_FLAGS = frozenset(
    [
        "--field",
        "--raw-field",
        "-F",
        "-f",
    ]
)

# Name each `gh api` flag that sets the request method.
METHOD_FLAGS = frozenset(
    [
        "--method",
        "-X",
    ]
)

# Name each `gh api` flag that consumes the token after it, so that token is
# never read as the endpoint.
API_FLAGS_TAKING_VALUE = frozenset(
    [
        "--cache",
        "--field",
        "--header",
        "--hostname",
        "--input",
        "--jq",
        "--method",
        "--preview",
        "--raw-field",
        "--template",
        "-F",
        "-H",
        "-X",
        "-f",
        "-p",
        "-q",
        "-t",
    ]
)

# Name each `gh pr`/`gh issue` flag that carries the comment body inline.
BODY_FLAGS = frozenset(
    [
        "--body",
        "-b",
    ]
)

# Name each `gh pr`/`gh issue` flag that reads the comment body from a file.
BODY_FILE_FLAGS = frozenset(
    [
        "--body-file",
        "-F",
    ]
)

# Match a GraphQL mutation touching a comment, a review or a reply.
COMMENT_MUTATION = re.compile(
    pattern=r"mutation[\s\S]*(comment|review|reply)",
    flags=re.IGNORECASE,
)

# Spot a GitHub comment post in a command shlex can't tokenize.
UNPARSEABLE_POST_HINT = re.compile(pattern=r"\bgh\s+(api|issue|pr)\b")


def split_commands(command: str) -> list[list[str]] | None:
    """
    Splits a Bash command into the token lists of its separate commands.

    :param command: Bash command as submitted by the tool call.
    :return: One token list per command, or None when the command holds a
        quote shlex can't close.
    """

    # Fold each line continuation away, so a flag on its own line stays part of
    # the command above it.
    joined = command.replace("\\\n", " ")
    lexer = shlex.shlex(
        joined,
        posix=True,
        punctuation_chars=SEPARATOR_CHARACTERS,
    )
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        return None

    commands: list[list[str]] = [[]]
    for token in tokens:
        if token.strip(SEPARATOR_CHARACTERS) == "":
            commands.append([])
        else:
            commands[-1].append(token)

    return [tokens for tokens in commands if tokens]


def read_file_for_display(path: str) -> str:
    """
    Returns a file's text for the approval prompt, or a note when it can't be read.

    :param path: Path the command reads the body from (e.g. `reply.md`).
    :return: The file's text, or a bracketed note naming the unreadable path.
    """
    try:
        return Path(path).expanduser().read_text()
    except OSError:
        return f"[can't read {path}; check the file before approving]"


def describe_field(
    flag: str,
    value: str,
) -> str:
    """
    Returns one `gh api` request field rendered for the approval prompt.

    :param flag: Flag that sent the field (e.g. `-f`, `--field`).
    :param value: Field as passed, `name=value` (e.g. `body=thanks`).
    :return: The field name and its value, with an `@file` value read in.
    """
    name, _, field_value = value.partition("=")
    is_typed_field = flag in ("-F", "--field")
    if is_typed_field and field_value.startswith("@"):
        field_value = read_file_for_display(path=field_value[1:])

    return f"{name}:\n{field_value}"


def describe_api_post(tokens: list[str]) -> str | None:
    """
    Describes a `gh api` call when it posts a comment.

    :param tokens: Tokens of one command, starting `gh api`.
    :return: The endpoint and every field the call sends, or None when the
        call reads or writes somewhere other than a comment.
    """
    endpoint = None
    method = None
    fields: list[str] = []
    input_path = None
    index = 2
    while index < len(tokens):
        token = tokens[index]
        flag, has_inline_value, inline_value = token.partition("=")
        if has_inline_value and flag.startswith("--") and flag in API_FLAGS_TAKING_VALUE:
            value = inline_value
            index += 1
        elif token in API_FLAGS_TAKING_VALUE and index + 1 < len(tokens):
            flag = token
            value = tokens[index + 1]
            index += 2
        elif token.startswith("-"):
            index += 1
            continue
        else:
            if endpoint is None:
                endpoint = token

            index += 1
            continue

        if flag in FIELD_FLAGS:
            fields.append(describe_field(flag=flag, value=value))
        elif flag in METHOD_FLAGS:
            method = value.upper()
        elif flag == "--input":
            input_path = value

    if endpoint is None or method == "GET" or (method is None and not fields and input_path is None):
        return None

    if endpoint == "graphql":
        query = "\n".join(fields)
        if not COMMENT_MUTATION.search(query):
            return None
    elif not COMMENT_PATH_SEGMENTS.intersection(endpoint.split("/")):
        return None

    lines = [f"gh api {endpoint}" + (f" ({method})" if method else "")]
    lines.extend(fields)
    if input_path is not None:
        lines.append(f"--input {input_path}:\n{read_file_for_display(path=input_path)}")

    return "\n\n".join(lines)


def describe_subcommand_post(tokens: list[str]) -> str:
    """
    Describes a `gh pr comment`, `gh pr review` or `gh issue comment` call.

    :param tokens: Tokens of one command, starting with a posting subcommand.
    :return: The subcommand with its target, then the body it sends.
    """
    target = []
    body = None
    index = 3
    while index < len(tokens):
        token = tokens[index]
        flag, has_inline_value, inline_value = token.partition("=")
        if has_inline_value and flag in BODY_FLAGS:
            body = inline_value
            index += 1
        elif has_inline_value and flag in BODY_FILE_FLAGS:
            body = read_file_for_display(path=inline_value)
            index += 1
        elif token in BODY_FLAGS and index + 1 < len(tokens):
            body = tokens[index + 1]
            index += 2
        elif token in BODY_FILE_FLAGS and index + 1 < len(tokens):
            body = read_file_for_display(path=tokens[index + 1])
            index += 2
        else:
            target.append(token)
            index += 1

    heading = " ".join(tokens[:3] + target)
    if body is None:
        return f"{heading}\n\n[no body flag; gh will open an editor or prompt]"

    return f"{heading}\n\nbody:\n{body}"


def describe_post(tokens: list[str]) -> str | None:
    """
    Describes one command when it posts a GitHub comment.

    :param tokens: Tokens of one command (e.g. `["gh", "api", ...]`).
    :return: What the post sends and where, or None when the command posts
        nothing.
    """
    if len(tokens) < 2 or tokens[0] != "gh":
        return None
    elif tokens[1] == "api":
        return describe_api_post(tokens=tokens)
    elif len(tokens) >= 3 and (tokens[1], tokens[2]) in POSTING_SUBCOMMANDS:
        return describe_subcommand_post(tokens=tokens)

    return None


def build_decision(
    decision: str,
    reason: str,
) -> dict:
    """
    Builds the hook output carrying a permission decision.

    :param decision: Permission decision (e.g. "ask", "deny").
    :param reason: Text shown with the decision.
    :return: Hook output object ready to serialize to stdout.
    """
    return {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }
    }


def decide(command: str) -> dict | None:
    """
    Decides how a Bash command that may post GitHub comments gets approved.

    :param command: Bash command as submitted by the tool call.
    :return: An ask decision for a lone post, a deny decision for a command
        holding several posts or a post beside anything else, or None when the
        command posts nothing.
    """
    commands = split_commands(command=command)
    if commands is None:
        if UNPARSEABLE_POST_HINT.search(command):
            reason = "Can't parse this command to check for a GitHub comment post. Approve it only after reading the full command."
            return build_decision(decision="ask", reason=reason)

        return None

    posts = [
        description for description in (describe_post(tokens=tokens) for tokens in commands) if description is not None
    ]
    if not posts:
        return None
    elif len(posts) > 1:
        reason = f"This command posts {len(posts)} GitHub comments at once. Send each post as its own Bash call, so each one gets its own approval."
        return build_decision(decision="deny", reason=reason)
    elif len(commands) > 1:
        reason = "This command chains a GitHub comment post with other commands. Run the post as its own Bash call, with the endpoint written out (no shell variables), so the approval covers that one post alone."
        return build_decision(decision="deny", reason=reason)

    reason = f"Post this GitHub comment?\n\n{posts[0]}"
    return build_decision(decision="ask", reason=reason)


def main() -> None:
    """Read the hook payload on stdin and print a decision for a GitHub comment post."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        # Fall through to the normal permission flow when stdin is not valid JSON.
        return

    if not isinstance(payload, dict):
        return

    tool_input = payload.get("tool_input") or {}
    if not isinstance(tool_input, dict):
        return

    command = tool_input.get("command")
    if not isinstance(command, str):
        return

    decision = decide(command=command)
    if decision is None:
        # Print nothing so the command falls through to the normal permission flow.
        return

    json.dump(
        decision,
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
