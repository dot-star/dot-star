#!/usr/bin/env bash
#
# UserPromptSubmit hook: fork the session into a new Ghostty or Terminal.app window when the
# prompt asks for one, then block the prompt, so the parent session spends no
# turn on it and stays where it was. `fork`, `fork <task>` or `f <task>` opens
# a window running a clean `claude` passed the task. `miss` (or the dictated
# `mis`), alone or followed by a comment, opens one passed `miss` and the
# comment, so the review of what was missed runs beside the session instead of
# costing it a turn.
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

# Block the prompt with a message shown to the user, never the model. Prefer
# `decision: "block"` over `continue: false`, which keeps the prompt in the
# transcript; the typed prompt returns to the input field.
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
    local is_miss=false

    # Match `fork` alone or followed by a task, `f` only followed by a task and
    # `miss` or `mis` alone or followed by a comment, case-insensitively. Leave
    # a bare `f` alone, since it already means fold.
    prompt_lower=$(printf '%s' "${prompt}" | tr '[:upper:]' '[:lower:]')
    if [[ "${prompt_lower}" =~ ^fork([[:space:]]|$) ]]; then
        trigger_length=4
    elif [[ "${prompt_lower}" =~ ^f[[:space:]]+[^[:space:]] ]]; then
        trigger_length=1
    elif [[ "${prompt_lower}" =~ ^(miss?)([[:space:]]|$) ]]; then
        trigger_length=${#BASH_REMATCH[1]}
        is_miss=true
    else
        return 0
    fi

    # Strip the trigger word and the whitespace after it, keeping the task as typed.
    task="${prompt:${trigger_length}}"
    task="${task#"${task%%[![:space:]]*}"}"

    # Hand a miss over as the `miss` token, then the comment, so the fork's
    # shorthand hook reads a dictated `mis` as `miss` too.
    if [[ "${is_miss}" == true ]]; then
        task="miss${task:+ ${task}}"
    fi

    if ! start_dir=$(open_fork_window "${session_id}" "${transcript_path}" "${cwd}" "${task}"); then
        block "${start_dir}"
    fi

    block "Forked into a new window (${start_dir})."
}

pass_handed_over_task
fork_typed_task
