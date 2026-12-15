#!/usr/bin/env bash

# Check that the hook records a session editing a repo's main checkout, and
# skips an edit in a linked worktree or outside any repo.
#
# Run: bash ai/files/Users/user/.claude/hooks/record_session_when_root_edited_test.sh

set -euo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/record_session_when_root_edited.sh"

# Build a throwaway repo with one linked worktree.
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
git init --quiet "${SANDBOX}/repo"
git \
    -C "${SANDBOX}/repo" \
    -c user.name="test" \
    -c user.email="test@example.com" \
    commit \
    --allow-empty \
    --quiet \
    --message "initial"
git -C "${SANDBOX}/repo" worktree add \
    --quiet \
    -b "feature" \
    "${SANDBOX}/repo/.claude/worktrees/feature"
mkdir "${SANDBOX}/loose"
touch \
    "${SANDBOX}/repo/root_file" \
    "${SANDBOX}/repo/.claude/worktrees/feature/worktree_file" \
    "${SANDBOX}/loose/loose_file"

SESSIONS_DIR="${SANDBOX}/repo/.git/claude-root-sessions"
SESSION_ID="12345678-90ab-cdef-1234-567890abcdef"

failures=0

# Feed the hook an Edit of <file_path> and check whether it recorded the session.
assert_edit() {
    local label="$1"
    local file_path="$2"
    local expected="$3"
    local actual="skipped"

    rm -rf -- "${SESSIONS_DIR}"
    jq \
        --arg path "${file_path}" \
        --arg sid "${SESSION_ID}" \
        --compact-output \
        --null-input \
        '{session_id: $sid, tool_name: "Edit", tool_input: {file_path: $path}}' |
        bash "${HOOK}"

    if [[ -f "${SESSIONS_DIR}/${SESSION_ID}" ]]; then
        actual="recorded"
    fi

    if [[ "${actual}" == "${expected}" ]]; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    expected: ${expected}"
        echo "    actual:   ${actual}"
        failures=$((failures + 1))
    fi
}

assert_edit "records an edit in the main checkout" "${SANDBOX}/repo/root_file" "recorded"
assert_edit "skips an edit in a linked worktree" "${SANDBOX}/repo/.claude/worktrees/feature/worktree_file" "skipped"
assert_edit "skips an edit outside any repo" "${SANDBOX}/loose/loose_file" "skipped"

# Check the worktree edit left nothing under the worktree's own git dir either.
if [[ -e "${SANDBOX}/repo/.git/worktrees/feature/claude-root-sessions" ]]; then
    echo "✗ writes nothing under the worktree's git dir"
    failures=$((failures + 1))
else
    echo "✓ writes nothing under the worktree's git dir"
fi

if [[ "${failures}" -gt 0 ]]; then
    exit 1
fi
