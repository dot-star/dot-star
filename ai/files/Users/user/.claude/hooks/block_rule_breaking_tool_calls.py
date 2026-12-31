#!/usr/bin/env python3
"""
PreToolUse hook: deny, ask or remind about a tool call that breaks one of the user's checkable rules.

The rules themselves live in `block_rule_breaking_tool_calls_rules.py` (pure,
tested from strings); this script only reads the payload and, when a rule needs
session history, the transcript. Bash calls get every rule; Write and Edit calls
get the temp-path rule only.

`block_rule_breaking_tool_calls_shell_rules.py` holds the rules that need no
session history, only the Bash command itself.

A Bash call that writes into a code file also gets the one-time code-style
block `remind_style_guide.sh` gives a session's first Edit or Write, since that
hook's matcher never sees a file written through Bash.

The transcript supplies two facts: which paths the session already touched (so
`git add` of a path it never touched asks first) and the last prompt plus the
skills run since (so a bare `c` accepting a commit offer goes through the
`commit` skill). A transcript that's missing or unreadable turns those two
rules off rather than guessing.

Usage:
    Wired in settings.json as a PreToolUse hook with a Bash matcher and again
    with a Write|Edit matcher.
"""

import json
import subprocess
import sys
from collections.abc import Iterable
from collections.abc import Iterator
from pathlib import Path
from typing import Any

from block_rule_breaking_tool_calls_parse import parse_command
from block_rule_breaking_tool_calls_rules import Decision
from block_rule_breaking_tool_calls_rules import SessionContext
from block_rule_breaking_tool_calls_rules import ToolCall
from block_rule_breaking_tool_calls_rules import decide_bash
from block_rule_breaking_tool_calls_rules import decide_file_write
from block_rule_breaking_tool_calls_rules import paths_filled_by_command
from block_rule_breaking_tool_calls_rules import repo_name
from block_rule_breaking_tool_calls_rules import strongest
from block_rule_breaking_tool_calls_rules import touched_paths_from_tool_calls
from block_rule_breaking_tool_calls_shell_rules import check_background_trim
from block_rule_breaking_tool_calls_shell_rules import check_build_flags
from block_rule_breaking_tool_calls_shell_rules import check_native_flag_pipes
from record_pending_paths_when_commit_all_requested_rules import handed_over_paths_file
from transcript_entries import entry_prompts

# Run the Edit/Write style hook beside this one, so a Bash write gets the same code-style block.
STYLE_GUIDE_HOOK = Path(__file__).resolve().parent / "remind_style_guide.sh"


def read_transcript(transcript_path: str) -> list[dict[str, Any]] | None:
    """
    Returns the transcript's entries in order.

    :param transcript_path: Path the hook payload names (a JSONL file).
    :return: Parsed entries, or None when the file can't be read.
    """
    try:
        with open(transcript_path, encoding="utf-8") as transcript:
            lines = transcript.readlines()
    except OSError:
        return None

    entries: list[dict[str, Any]] = []
    for line in lines:
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue

        if isinstance(entry, dict):
            entries.append(entry)

    return entries


def content_blocks(entry: dict[str, Any]) -> Iterator[dict[str, Any]]:
    """
    Yields each content block of a transcript entry's message.

    :param entry: Transcript entry (e.g. an assistant turn).
    :return: The message's blocks; a plain-string message yields a single text block.
    """
    message = entry.get("message")
    if not isinstance(message, dict):
        return

    content = message.get("content")
    if isinstance(content, str):
        yield {"type": "text", "text": content}
    elif isinstance(content, list):
        for block in content:
            if isinstance(block, dict):
                yield block


def prompt_text(entry: dict[str, Any]) -> str | None:
    """
    Returns the text a user typed in a main-session entry, or None when the entry holds no typed prompt.

    Shares `transcript_entries`' reading, so text the harness injects (task
    notifications, system reminders) never counts as the last prompt.

    :param entry: Transcript entry.
    :return: The prompt text, or None for tool results, injected turns and subagent entries.
    """
    if entry.get("isSidechain"):
        return None

    prompts = entry_prompts(entry)
    if prompts:
        return "\n".join(prompts)
    else:
        return None


def tool_calls_in(
    entry: dict[str, Any],
    in_flight_id: object,
    fallback_cwd: str,
) -> list[ToolCall]:
    """
    Returns the tool calls an assistant entry made, leaving out the in-flight one.

    :param entry: Transcript entry.
    :param in_flight_id: The pending call's `tool_use_id`, which never vouches for itself.
    :param fallback_cwd: Directory to credit a call to when the entry names none.
    :return: The calls in order, empty for any entry other than an assistant turn.
    """
    # Keep sidechain entries: a subagent's own transcript marks every entry as one, so skipping them
    # would hide each edit the subagent made from its own `git add`.
    if entry.get("type") != "assistant":
        return []

    calls: list[ToolCall] = []
    for block in content_blocks(entry=entry):
        if block.get("type") != "tool_use" or not isinstance(block.get("input"), dict):
            continue

        if block.get("id") is not None and block.get("id") == in_flight_id:
            continue

        entry_cwd = entry.get("cwd")
        calls.append(
            ToolCall(
                name=str(block.get("name")),
                tool_input=block["input"],
                cwd=entry_cwd if isinstance(entry_cwd, str) else fallback_cwd,
            )
        )

    return calls


def agent_transcript_path(
    transcript_path: str,
    agent_id: object,
) -> str | None:
    """
    Returns where a subagent's own transcript sits beside the session transcript, or None outside a subagent.

    :param transcript_path: Session transcript (e.g. `<dir>/<session_id>.jsonl`).
    :param agent_id: The payload's `agent_id`, present only on a subagent's calls.
    :return: `<dir>/<session_id>/subagents/agent-<agent_id>.jsonl`, or None without an agent id.
    """
    if not isinstance(agent_id, str):
        return None
    elif not agent_id:
        return None

    return str(Path(transcript_path).with_suffix("") / "subagents" / f"agent-{agent_id}.jsonl")


def string_field(
    payload: dict[str, Any],
    key: str,
) -> str:
    """
    Returns a payload field when it holds a string.

    :param payload: Hook payload from stdin.
    :param key: Field name (e.g. `cwd`).
    :return: The value, or "" when it's missing or not a string.
    """
    value = payload.get(key)
    if isinstance(value, str):
        return value
    else:
        return ""


def git_output(
    cwd: str,
    arguments: list[str],
) -> str:
    """
    Returns what a git command prints when run in the cwd.

    :param cwd: Directory the session is in.
    :param arguments: Words after `git -C <cwd>` (e.g. `["config", "--get", "user.name"]`).
    :return: The command's stdout, or "" when there is no cwd or git can't run.
    """
    if not cwd:
        return ""

    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                cwd,
                *arguments,
            ],
            # Read a failed lookup as empty; git exits 1 for an unset config key, which is no error here.
            check=False,
            capture_output=True,
            text=True,
            timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""

    return result.stdout


def allows_type_prefix(cwd: str) -> bool:
    """
    Returns whether the repo at the cwd opts into type-prefixed commit subjects.

    Read from repo-local git config, so the repos needing it stay out of this public file.

    :param cwd: Directory the session is in.
    :return: True when `dotstar.commitTypePrefix` is true there.
    """
    output = git_output(
        cwd=cwd,
        arguments=[
            "config",
            "--type=bool",
            "--get",
            "dotstar.commitTypePrefix",
        ],
    )

    return output.strip() == "true"


def read_local_branches(cwd: str) -> frozenset[str]:
    """
    Returns the names of the checkout's local branches.

    :param cwd: Directory the session is in.
    :return: Branch names (e.g. `main`), empty outside a repo.
    """
    output = git_output(
        cwd=cwd,
        arguments=[
            "for-each-ref",
            "--format=%(refname:lstrip=2)",
            "refs/heads",
        ],
    )

    return frozenset(output.splitlines())


def read_remote_repos(cwd: str) -> frozenset[str]:
    """
    Returns the `owner/repo` each of the checkout's remotes points at.

    :param cwd: Directory the session is in.
    :return: Names as `repo_name` gives them, empty without a remote.
    """
    output = git_output(
        cwd=cwd,
        arguments=[
            "config",
            "--get-regexp",
            r"^remote\..*\.url$",
        ],
    )

    repos: set[str] = set()
    for line in output.splitlines():
        repos.add(repo_name(text=line.split(" ", 1)[-1]))

    return frozenset(repos)


def build_context(
    payload: dict[str, Any],
    needs_transcript: bool,
    needs_branches: bool,
) -> SessionContext:
    """
    Builds the session context the rules judge against.

    :param payload: Hook payload from stdin.
    :param needs_transcript: Whether any rule needs history; skips the read when not.
    :param needs_branches: Whether any rule needs the checkout's branches and remotes; skips the read when not.
    :return: The context.
    """
    cwd = string_field(payload=payload, key="cwd")
    session_id = string_field(payload=payload, key="session_id")
    transcript_path = string_field(payload=payload, key="transcript_path")
    entries = read_transcript(transcript_path=transcript_path) if needs_transcript and transcript_path else None
    local_branches = read_local_branches(cwd=cwd) if needs_branches else frozenset()
    remote_repos = read_remote_repos(cwd=cwd) if needs_branches else frozenset()

    if entries is None:
        return SessionContext(
            cwd=cwd,
            session_id=session_id,
            has_transcript=False,
            touched_paths=frozenset(),
            handed_over_paths=frozenset(),
            last_prompt=None,
            skills_since_prompt=frozenset(),
            type_prefix_allowed=allows_type_prefix(cwd=cwd),
            local_branches=local_branches,
            remote_repos=remote_repos,
        )

    # Leave out the in-flight call, which the transcript may already hold, so it never vouches for itself.
    in_flight_id = payload.get("tool_use_id")
    calls: list[ToolCall] = []
    last_prompt: str | None = None
    skills: set[str] = set()
    for entry in entries:
        prompt = prompt_text(entry=entry)
        if prompt is not None:
            last_prompt = prompt
            skills = set()
            continue

        for call in tool_calls_in(entry=entry, in_flight_id=in_flight_id, fallback_cwd=cwd):
            calls.append(call)
            if call.name == "Skill":
                skills.add(str(call.tool_input.get("skill", "")))

    # Count a subagent's own edits too: its calls arrive carrying the parent's transcript, which never holds them.
    agent_transcript = agent_transcript_path(transcript_path=transcript_path, agent_id=payload.get("agent_id"))
    agent_entries = read_transcript(transcript_path=agent_transcript) if agent_transcript is not None else None
    for entry in agent_entries or []:
        calls.extend(tool_calls_in(entry=entry, in_flight_id=in_flight_id, fallback_cwd=cwd))

    return SessionContext(
        cwd=cwd,
        session_id=session_id,
        has_transcript=True,
        touched_paths=touched_paths_from_tool_calls(calls=calls),
        handed_over_paths=read_handed_over_paths(session_id=session_id),
        last_prompt=last_prompt,
        skills_since_prompt=frozenset(skills),
        type_prefix_allowed=allows_type_prefix(cwd=cwd),
        local_branches=local_branches,
        remote_repos=remote_repos,
    )


def read_handed_over_paths(session_id: str) -> frozenset[str]:
    """
    Returns the paths a `ca` prompt handed the session, as saved by its prompt-time hook.

    :param session_id: Raw session id from the hook payload.
    :return: Absolute paths, empty when no `ca` prompt arrived or the list is unreadable.
    """
    source = handed_over_paths_file(session_id=session_id)
    if source is None:
        return frozenset()

    try:
        text = source.read_text()
    except OSError:
        return frozenset()

    return frozenset(line for line in text.split("\n") if line)


def code_style_block(
    paths: Iterable[str],
    session_id: str,
) -> Decision | None:
    """
    Returns the one-time code-style block `remind_style_guide.sh` gives a session's first code edit, for a Bash write.

    Runs that hook as if an Edit targeted each file, so it alone decides what
    counts as code and keeps the once-per-session marker.

    :param paths: Absolute files the Bash command writes content into.
    :param session_id: Raw session id from the hook payload.
    :return: The deny carrying `code-style.md`, or None once the session already got it.
    """
    for path in sorted(paths):
        style_payload = {
            "session_id": session_id,
            "tool_input": {"file_path": path},
            "tool_name": "Edit",
        }
        try:
            result = subprocess.run(
                [str(STYLE_GUIDE_HOOK)],
                input=json.dumps(style_payload),
                check=False,
                capture_output=True,
                text=True,
                timeout=5,
            )
        except (OSError, subprocess.TimeoutExpired):
            return None

        try:
            hook_output = json.loads(result.stdout).get("hookSpecificOutput", {})
        except (json.JSONDecodeError, AttributeError):
            continue

        if hook_output.get("permissionDecision") == "deny":
            return Decision(verdict="deny", reason=str(hook_output.get("permissionDecisionReason", "")))

    return None


def build_output(decision: Decision) -> dict[str, Any]:
    """
    Builds the hook output carrying a decision and its reason.

    A reminder carries `additionalContext` alone, with no `permissionDecision`:
    `allow` would skip a prompt the call would otherwise get, while an absent
    decision leaves the normal permission flow in charge.

    :param decision: The verdict the rules reached.
    :return: Hook output object ready to serialize to stdout.
    """
    if decision.verdict == "remind":
        return {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "additionalContext": decision.reason,
            }
        }

    return {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision.verdict,
            "permissionDecisionReason": decision.reason,
        }
    }


def installed_build(tool: str) -> str:
    """
    Returns which build of a tool is on PATH, read off its own version banner.

    The GNU ones name themselves; the BSD ones answer `--version` with their own
    text or reject the flag outright.

    :param tool: Program name (e.g. `sed`).
    :return: "GNU" or "BSD".
    """
    try:
        result = subprocess.run(
            [
                tool,
                "--version",
            ],
            # Read a rejected flag as an answer: only the BSD builds reject it.
            check=False,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired):
        return "BSD"

    if "GNU" in result.stdout:
        return "GNU"
    else:
        return "BSD"


def decide_shell(
    command: str,
    run_in_background: bool,
) -> list[Decision]:
    """
    Returns every verdict the shell rules reach for a Bash command.

    :param command: Command as submitted by the Bash tool call.
    :param run_in_background: Whether the call runs in the background.
    :return: Verdicts, empty when none fires or the command can't be parsed.
    """
    parsed = parse_command(command=command)
    if parsed is None:
        return []

    decisions: list[Decision] = []
    decisions.extend(check_background_trim(parsed=parsed, run_in_background=run_in_background))
    decisions.extend(check_build_flags(parsed=parsed, read_build=installed_build))
    decisions.extend(check_native_flag_pipes(parsed=parsed))
    return decisions


def decide(payload: dict[str, Any]) -> Decision | None:
    """
    Returns the verdict for one hook payload.

    :param payload: Hook payload from stdin.
    :return: The verdict, or None to fall through to the normal permission flow.
    """
    tool_name = payload.get("tool_name")
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return None

    if tool_name == "Bash":
        command = tool_input.get("command")
        if not isinstance(command, str):
            return None

        # Read the transcript only for the git rules that need history; most calls never touch git.
        needs_transcript = "git" in command

        # Read the branches only for the rule about opening a PR.
        needs_branches = "gh" in command and "create" in command
        context = build_context(
            payload=payload,
            needs_transcript=needs_transcript,
            needs_branches=needs_branches,
        )
        decisions = decide_shell(
            command=command,
            run_in_background=tool_input.get("run_in_background") is True,
        )
        session_decision = decide_bash(command=command, context=context)
        if session_decision is not None:
            decisions.append(session_decision)

        decision = strongest(decisions=decisions)
        if decision is not None and decision.verdict == "deny":
            # Leave the code-style block for a write that runs, since it fires once per session.
            return decision

        filled_paths = paths_filled_by_command(command=command, cwd=context.cwd)
        style_block = code_style_block(paths=filled_paths, session_id=context.session_id)
        if style_block is not None:
            return style_block
        else:
            return decision
    elif tool_name in ("Edit", "MultiEdit", "Write"):
        file_path = tool_input.get("file_path")
        if not isinstance(file_path, str):
            return None

        context = build_context(payload=payload, needs_transcript=False, needs_branches=False)
        return decide_file_write(file_path=file_path, context=context)
    else:
        return None


def main() -> None:
    """Read the hook payload on stdin and print a decision when a rule fires."""
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        # Fall through to the normal permission flow when stdin is not valid JSON.
        return

    if not isinstance(payload, dict):
        return

    decision = decide(payload=payload)
    if decision is None:
        # Print nothing so the call falls through to the normal permission flow.
        return

    json.dump(
        build_output(decision=decision),
        sys.stdout,
        separators=(",", ":"),
    )


if __name__ == "__main__":
    main()
