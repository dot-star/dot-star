#!/usr/bin/env bash
#
# UserPromptSubmit hook: fork the session into a new Ghostty or Terminal.app window when the
# prompt asks for one, then block the prompt, so the parent session spends no
# turn on it and stays where it was. `fork`, `fork <task>` or `f <task>` opens
# a window running a clean `claude` passed the task. A bare `miss` (or the
# dictated `mis`) opens one passed `miss`, so the review of what was missed
# runs beside the session instead of costing it a turn.
#
# See fork_session_window.inc.sh for how the window opens.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/fork_session_window.inc.sh"

# Read every field in one jq call, since the hook runs on every prompt. Split
# on NUL so a multi-line prompt survives.
{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' session_id
    IFS= read -r -d '' transcript_path
    IFS= read -r -d '' cwd
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // "", .transcript_path // "", .cwd // ""'
)

# Block the prompt with a message shown to the user, never to the model. Use
# `decision: "block"` over `continue: false`, which keeps the prompt in the
# transcript; the cost is the typed prompt returning to the input field.
block() {
    command jq \
        --null-input \
        --compact-output \
        --arg reason "$1" \
        '{decision: "block", reason: $reason}'
    exit 0
}

# Let a fork's first prompt, the task its parent handed over, through once and delete the task file.
# Skip matching it as a trigger, which would fork the fork without end.
pass_handed_over_task() {
    if [ -z "${CLAUDE_FORK_TASK_FILE:-}" ]; then
        return 0
    elif [ ! -f "${CLAUDE_FORK_TASK_FILE}" ]; then
        return 0
    fi

    rm -f -- "${CLAUDE_FORK_TASK_FILE}"
    exit 0
}

# Fork with the typed task when the prompt is a fork command.
fork_typed_task() {
    local prompt_lower
    local trigger_length
    local task
    local start_dir

    # Match `fork` alone or followed by a task, `f` only followed by a task and
    # a bare `miss` or `mis`, case-insensitively. Leave a bare `f` alone, since
    # it already means fold.
    prompt_lower=$(printf '%s' "${prompt}" | tr '[:upper:]' '[:lower:]')
    if [[ "${prompt_lower}" =~ ^fork([[:space:]]|$) ]]; then
        trigger_length=4
    elif [[ "${prompt_lower}" =~ ^f[[:space:]]+[^[:space:]] ]]; then
        trigger_length=1
    elif [[ "${prompt_lower}" =~ ^miss?[[:space:]]*$ ]]; then
        task="miss"
    else
        return 0
    fi

    # Strip the trigger word and the whitespace after it, keeping the task as typed.
    if [ -z "${task:-}" ]; then
        task="${prompt:${trigger_length}}"
        task="${task#"${task%%[![:space:]]*}"}"
    fi

    if ! start_dir=$(open_fork_window "${session_id}" "${transcript_path}" "${cwd}" "${task}"); then
        block "${start_dir}"
    fi

    block "Forked into a new window (${start_dir})."
}

pass_handed_over_task
fork_typed_task
