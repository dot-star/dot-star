"""
Read a Claude Code session transcript into the pieces hooks decide on.

Import-only (no shebang, not executable): hooks that judge a tool call by what
the session did before it (`ask_when_edit_skips_worktree.py`,
`deny_prune_mark_while_background_tasks_run.py`) share this reader, and so does
the transcript replay their tests and audits run.

The transcript is an undocumented JSONL format, so every accessor tolerates a
missing or oddly shaped field and skips the entry rather than raising.
"""

import json
from typing import Any

# Skip prompts the harness injects as user turns rather than ones the user typed.
INJECTED_PROMPT_PREFIXES = (
    "<command-",
    "<local-command-",
    "<system-reminder>",
    "<task-notification>",
    "[Request interrupted",
)


def load_entries(transcript_path: str) -> list[dict[str, Any]]:
    """
    Returns every JSON object in a transcript, skipping lines that don't parse.

    :param transcript_path: Path to the session's JSONL transcript.
    :return: Entries in file order; empty when the file can't be read.
    """
    entries: list[dict[str, Any]] = []
    try:
        with open(transcript_path, encoding="utf-8") as handle:
            for line in handle:
                try:
                    entry = json.loads(line)
                except json.JSONDecodeError:
                    continue

                if isinstance(entry, dict):
                    entries.append(entry)
    except OSError:
        return []

    return entries


def message_content(entry: dict[str, Any]) -> list[dict[str, Any]] | str | None:
    """
    Returns an entry's message content: a string, a list of blocks, or None.

    :param entry: One transcript entry.
    :return: The content, or None when the entry carries no message.
    """
    message = entry.get("message")
    if not isinstance(message, dict):
        return None

    content = message.get("content")
    if isinstance(content, str):
        return content
    elif isinstance(content, list):
        return [block for block in content if isinstance(block, dict)]
    else:
        return None


def user_prompts(entries: list[dict[str, Any]]) -> list[str]:
    """
    Returns the prompts the user typed, oldest first.

    Tool results ride in user entries too, so only plain text counts, and text
    the harness injects (slash-command echoes, task notifications) is skipped.

    :param entries: Transcript entries.
    :return: Prompt texts.
    """
    prompts: list[str] = []
    for entry in entries:
        prompts.extend(entry_prompts(entry))

    return prompts


def entry_prompts(entry: dict[str, Any]) -> list[str]:
    """
    Returns the prompts the user typed in one transcript entry.

    :param entry: One transcript entry.
    :return: Its typed texts; empty for an assistant turn, a meta entry or text the harness injects.
    """
    if entry.get("type") != "user" or entry.get("isMeta"):
        return []

    content = message_content(entry)
    if isinstance(content, str):
        texts = [content]
    elif isinstance(content, list):
        texts = [
            block["text"] for block in content if block.get("type") == "text" and isinstance(block.get("text"), str)
        ]
    else:
        texts = []

    prompts: list[str] = []
    for text in texts:
        if not text.lstrip().startswith(INJECTED_PROMPT_PREFIXES):
            prompts.append(text)

    return prompts


def tool_uses(entries: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """
    Returns every tool call the assistant made, oldest first.

    :param entries: Transcript entries.
    :return: The `tool_use` blocks, each with `id`, `name` and `input`.
    """
    uses: list[dict[str, Any]] = []
    for entry in entries:
        if entry.get("type") != "assistant":
            continue

        content = message_content(entry)
        if not isinstance(content, list):
            continue

        for block in content:
            if block.get("type") == "tool_use":
                uses.append(block)

    return uses


def tool_result_texts(entries: list[dict[str, Any]]) -> dict[str, str]:
    """
    Returns each tool result's text, keyed by the tool call it answers.

    :param entries: Transcript entries.
    :return: Map of `tool_use_id` to the result's text.
    """
    results: dict[str, str] = {}
    for entry in entries:
        content = message_content(entry)
        if not isinstance(content, list):
            continue

        for block in content:
            if block.get("type") != "tool_result" or not isinstance(block.get("tool_use_id"), str):
                continue

            result = block.get("content")
            if isinstance(result, str):
                text = result
            elif isinstance(result, list):
                text = "\n".join(
                    part["text"] for part in result if isinstance(part, dict) and isinstance(part.get("text"), str)
                )
            else:
                text = ""

            results[block["tool_use_id"]] = text

    return results
