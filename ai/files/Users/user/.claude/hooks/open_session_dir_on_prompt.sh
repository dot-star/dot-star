#!/usr/bin/env bash
#
# UserPromptSubmit hook: open the session's tmp dir when the whole prompt is
# `O`, as `!o` does, then block the prompt, so the session spends no turn on it.
#
# Listed in `blocking_hooks` in mark_turn_busy_unless_prompt_blocked.sh, which
# runs it on every UserPromptSubmit.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/claude_session_dir.inc.sh"

# Read every field in one jq call, since the hook runs on every prompt. Split
# on NUL so a multi-line prompt survives.
{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' session_id
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // ""'
)

# Match only a bare capital, leaving lowercase free to pick a menu's `[o]` option.
if [[ ! "${prompt}" =~ ^[[:space:]]*O[[:space:]]*$ ]]; then
    exit 0
fi

session_dir=$(claude_session_dir "${session_id}")
if error=$(open "${session_dir}" 2>&1); then
    reason="Opened ${session_dir}."
else
    reason="Couldn't open \"${session_dir}\": ${error}"
fi

# Prefer `decision: "block"` over `continue: false`, which keeps the prompt in the transcript.
command jq \
    --null-input \
    --compact-output \
    --arg "reason" "${reason}" \
    '{decision: "block", reason: $reason}'
