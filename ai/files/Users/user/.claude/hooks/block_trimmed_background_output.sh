#!/usr/bin/env bash
# PreToolUse hook: deny a background Bash command whose last stage pipes into
# tail or head. Reading the task's output file mid-run is the only progress
# report a background command gives, and the trim hides it.

set -u

{
    IFS= read -r -d '' cmd
    IFS= read -r -d '' run_in_background
} < <(
    command jq \
        --raw-output0 \
        '(.tool_input.command // "" | tostring), (.tool_input.run_in_background // false | tostring)'
)

if [[ "${run_in_background}" != "true" ]]; then
    exit 0
fi

# Put each command of a `;`, `&&` or `||` chain on its own line, so a trim
# ending any of them is a line end the patterns below anchor to.
commands_by_line="${cmd//&&/$'\n'}"
commands_by_line="${commands_by_line//||/$'\n'}"
commands_by_line="${commands_by_line//;/$'\n'}"

# Match only a command's last stage, so a trim feeding a later stage (or a
# `tail` named inside an argument) doesn't trip it.
last_stage_is_tail='\|[[:space:]]*tail([[:space:]][^|;&]*)?$'
last_stage_is_head='\|[[:space:]]*head([[:space:]][^|;&]*)?$'

# Report whether any command in the chain holds the given pattern.
command_matches() {
    local pattern="$1"

    printf '%s' "${commands_by_line}" |
        command grep \
            --quiet \
            --extended-regexp \
            -- "${pattern}"
}

guidance=""
if command_matches "${last_stage_is_tail}"; then
    guidance=$'tail can\'t know which lines are the last ones until the command exits, so the output file stays empty for the whole run.'
elif command_matches "${last_stage_is_head}"; then
    guidance=$'head ends the run early: once it has its lines and exits, the command dies on its next write.'
fi

if [[ -z "${guidance}" ]]; then
    exit 0
fi

reason=$'Drop the trailing trim from this background command, so its output file fills as it runs.\n'
reason+=$'\n'"${guidance}"$'\n'
reason+=$'\nRead the output file partway through (or watch it with Monitor) to report progress, then trim the finished file with tail if the log runs long.'

command jq \
    --null-input \
    --compact-output \
    --arg reason "${reason}" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
