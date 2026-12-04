#!/usr/bin/env bash
#
# List the live Claude sessions that have edited a repo's main checkout
# directly, most recent first, from the files
# hooks/record_session_when_root_edited.sh leaves under
# <git-common-dir>/claude-root-sessions/. Drop the file of a session that has
# ended along the way.
#
# Usage: list_root_sessions.sh <path inside the repo>
#
# Sample output:
#   dot-star-12  edited 4m ago   Fix alias quoting
#   dot-star-3a  edited 52m ago  Add retry cap

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/../files/Users/user/.claude/hooks/claude_session_dir.inc.sh"

if [[ "$#" -ne 1 ]]; then
    echo "Usage: $(basename -- "$0") <path inside the repo>" >&2
    exit 2
fi

common_dir="$(
    git -C "$1" rev-parse \
        --path-format="absolute" \
        --git-common-dir
)"
sessions_dir="${common_dir}/claude-root-sessions"

# Print a session's pid and name from the live registry, NUL-separated, or
# nothing when no registry names it.
registry_entry_for() {
    local session_id="$1"
    local registries=()

    shopt -s nullglob
    registries=("${HOME}/.claude/sessions/"*".json")
    shopt -u nullglob

    if [[ "${#registries[@]}" -eq 0 ]]; then
        return 0
    fi

    command jq \
        --arg session_id "${session_id}" \
        --raw-output0 \
        --slurp \
        'first(.[] | select(.sessionId == $session_id)) | (.pid // "" | tostring), .name // ""' \
        "${registries[@]}"
}

# Print an age in seconds as minutes, hours or days.
format_age() {
    local seconds="$1"

    if [[ "${seconds}" -lt 3600 ]]; then
        printf '%sm' "$((seconds / 60))"
    elif [[ "${seconds}" -lt 86400 ]]; then
        printf '%sh' "$((seconds / 3600))"
    else
        printf '%sd' "$((seconds / 86400))"
    fi
}

rows=""
now="$(date +%s)"

shopt -s nullglob
session_files=("${sessions_dir}/"*)
shopt -u nullglob

for session_file in "${session_files[@]+"${session_files[@]}"}"; do
    session_id="$(basename -- "${session_file}")"
    pid=""
    name=""
    {
        IFS= read -r -d '' pid || true
        IFS= read -r -d '' name || true
    } < <(registry_entry_for "${session_id}")

    # Drop the file of a session that has ended: no registry, or a dead pid.
    if [[ -z "${pid}" ]]; then
        rm --force -- "${session_file}"
        continue
    elif ! kill -0 "${pid}" 2>/dev/null; then
        rm --force -- "${session_file}"
        continue
    fi

    objective_file="$(claude_session_dir "${session_id}")/objective"
    objective="(no objective written)"
    if [[ -f "${objective_file}" ]]; then
        objective="$(head --lines=1 -- "${objective_file}")"
    fi

    edited_at="$(stat --format="%Y" -- "${session_file}")"
    age="$(format_age "$((now - edited_at))")"
    rows+="${edited_at}"$'\t'"${name}"$'\t'"edited ${age} ago"$'\t'"${objective}"$'\n'
done

if [[ -z "${rows}" ]]; then
    echo "No live session has edited the main checkout of ${common_dir%/.git} directly."
    exit 0
fi

printf '%s' "${rows}" |
    sort \
        --numeric-sort \
        --reverse |
    cut --fields="2-" |
    column \
        -s $'\t' \
        -t
