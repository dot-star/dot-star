#!/usr/bin/env bash

# Check that the reader lists a live session that edited root, and drops the
# file of a session whose registry is gone or whose pid is dead.
#
# Run: bash ai/claude/list_root_sessions_test.sh

set -euo pipefail

READER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/list_root_sessions.sh"

SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
git init --quiet "${SANDBOX}/repo"
mkdir -p \
    "${SANDBOX}/home/.claude/sessions" \
    "${SANDBOX}/repo/.git/claude-root-sessions"

LIVE_ID="12345678-90ab-cdef-1234-567890abcdef"
DEAD_ID="23456789-0abc-def1-2345-67890abcdef1"
GONE_ID="34567890-abcd-ef12-3456-7890abcdef12"

# Register a live session under this test's own pid and a dead one under a pid
# no process holds; leave the third with no registry at all.
dead_pid=99999999
jq \
    --arg pid "$$" \
    --arg sid "${LIVE_ID}" \
    --null-input \
    '{pid: ($pid | tonumber), name: "repo-12", sessionId: $sid}' \
    >"${SANDBOX}/home/.claude/sessions/$$.json"
jq \
    --arg pid "${dead_pid}" \
    --arg sid "${DEAD_ID}" \
    --null-input \
    '{pid: ($pid | tonumber), name: "repo-34", sessionId: $sid}' \
    >"${SANDBOX}/home/.claude/sessions/${dead_pid}.json"
for session_id in "${LIVE_ID}" "${DEAD_ID}" "${GONE_ID}"; do
    touch "${SANDBOX}/repo/.git/claude-root-sessions/${session_id}"
done

output="$(HOME="${SANDBOX}/home" bash "${READER}" "${SANDBOX}/repo")"

failures=0

# Report <label> as passing when <condition> succeeds.
check() {
    local label="$1"
    shift

    if "$@"; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    output: ${output}"
        failures=$((failures + 1))
    fi
}

lists_live_session() {
    [[ "${output}" == *"repo-12"*"edited 0m ago"* ]]
}

omits_dead_session() {
    [[ "${output}" != *"repo-34"* ]]
}

drops_ended_files() {
    if [[ -e "${SANDBOX}/repo/.git/claude-root-sessions/${DEAD_ID}" ]]; then
        return 1
    elif [[ -e "${SANDBOX}/repo/.git/claude-root-sessions/${GONE_ID}" ]]; then
        return 1
    else
        return 0
    fi
}

keeps_live_file() {
    [[ -e "${SANDBOX}/repo/.git/claude-root-sessions/${LIVE_ID}" ]]
}

check "lists the live session" lists_live_session
check "omits the dead session" omits_dead_session
check "drops the files of ended sessions" drops_ended_files
check "keeps the live session's file" keeps_live_file

if [[ "${failures}" -gt 0 ]]; then
    exit 1
fi
