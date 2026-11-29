#!/usr/bin/env bash
#
# UserPromptSubmit hook: when a prompt mentions another Claude session, list
# every live peer with its objective and latest prompt, so the session can pick
# the one meant and reach it with SendMessage without asking which.
#
# Reads Claude Code's per-process registry (~/.claude/sessions/<pid>.json), an
# undocumented format: a registry file missing a field gets reported in the
# context rather than silently skipped.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/claude_session_dir.inc.sh"

{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' own_session_id
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // ""'
)

# Return success when the prompt points at a session other than this one.
mentions_peer_session() {
    local lowered

    # Lowercase with tr: macOS ships bash 3.2, which lacks ${var,,}.
    lowered="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

    case "${lowered}" in
    *"another session"* | *"other session"* | *"peer session"* | *"another claude"* | *"other claude"*)
        return 0
        ;;
    esac

    if names_live_session "${lowered}"; then
        return 0
    fi

    return 1
}

# Return success when the lowercased prompt carries a registered session's name (e.g. foo-12).
names_live_session() {
    local lowered="$1"
    local name
    local registries=()

    shopt -s nullglob
    registries=("${HOME}/.claude/sessions/"*".json")
    shopt -u nullglob

    if [[ "${#registries[@]}" -eq 0 ]]; then
        return 1
    fi

    while IFS= read -r name; do
        if [[ -z "${name}" ]]; then
            continue
        elif [[ "${lowered}" == *"${name}"* ]]; then
            return 0
        fi
    done < <(command jq --raw-output '.name // "" | ascii_downcase' "${registries[@]}")

    return 1
}

if ! mentions_peer_session "${prompt}"; then
    exit 0
fi

# Echo the last prompt the user typed into a transcript, flattened and cut short.
latest_typed_prompt() {
    local transcript="$1"

    tail -n 400 "${transcript}" |
        command jq \
            --raw-output \
            --slurp \
            '[.[] | select(.type == "user" and (.message.content | type) == "string" and (.isMeta | not)) | .message.content] | last // "" | gsub("\\s+"; " ") | .[0:160]'
}

rows=""
problems=""
for registry in "${HOME}/.claude/sessions/"*".json"; do
    if [[ ! -f "${registry}" ]]; then
        continue
    fi

    {
        IFS= read -r -d '' pid
        IFS= read -r -d '' name
        IFS= read -r -d '' session_id
        IFS= read -r -d '' cwd
        IFS= read -r -d '' state
    } < <(
        command jq \
            --raw-output0 \
            '(.pid // "" | tostring), .name // "", .sessionId // "", .cwd // "", .status // ""' \
            "${registry}"
    )

    if [[ -z "${name}" || -z "${session_id}" ]]; then
        problems+=$'\n'"- ${registry} lacks a name or sessionId field; the registry format may have changed."
        continue
    elif [[ "${session_id}" == "${own_session_id}" ]]; then
        continue
    elif ! kill -0 "${pid}" 2>/dev/null; then
        continue
    fi

    objective_file="$(claude_session_dir "${session_id}")/objective"
    objective="(none written)"
    if [[ -f "${objective_file}" ]]; then
        objective="$(head -n 1 "${objective_file}")"
    fi

    transcript=""
    latest_prompt="(no transcript found)"
    for candidate in "${HOME}/.claude/projects/"*"/${session_id}.jsonl"; do
        if [[ -f "${candidate}" ]]; then
            transcript="${candidate}"
            latest_prompt="$(latest_typed_prompt "${transcript}")"
        fi
    done

    rows+=$'\n'"- ${name} (${state}) in ${cwd}"
    rows+=$'\n'"  objective: ${objective}"
    rows+=$'\n'"  latest prompt: ${latest_prompt}"
    rows+=$'\n'"  transcript: ${transcript}"
done

context="The prompt mentions another Claude session. Live peer sessions on this machine:"
if [[ -z "${rows}" ]]; then
    context+=$'\n- (none besides this one)'
else
    context+="${rows}"
fi

if [[ -n "${problems}" ]]; then
    context+=$'\nRegistry problems:'
    context+="${problems}"
fi

context+=$'\nPick the session the prompt means by its objective, latest prompt or directory; reach it with SendMessage using its name.'
context+=$'\nWhen two still fit, read the last few turns of each transcript before asking which one was meant.'

command jq \
    --null-input \
    --compact-output \
    --arg context "${context}" \
    '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $context}}'
