#!/usr/bin/env bash

# Check that the hook records the worktree EnterWorktree enters or a Bash command creates or works in,
# skipping paths that don't exist (an unexpanded "$R/..." among them), and the
# repo an edited file sits in or a Bash command clones or works in, worktree or
# not.
#
# Run: bash ai/files/Users/user/.claude/hooks/record_worktree_for_statusline_test.sh

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/record_worktree_for_statusline.sh"

# Build a throwaway repo with two linked worktrees.
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
git init --quiet "${SANDBOX}/repo"
git \
    -C "${SANDBOX}/repo" \
    -c user.name="test" \
    -c user.email="test@example.com" \
    commit \
    --allow-empty \
    --quiet \
    --message "initial"
for name in first second; do
    git -C "${SANDBOX}/repo" worktree add \
        --quiet \
        -b "${name}" \
        "${SANDBOX}/repo/worktrees/${name}"
done

mkdir "${SANDBOX}/loose"
git init --quiet "${SANDBOX}/other"

SESSION_ID="test-record-worktree-$$"
MARKER="/tmp/claude/${SESSION_ID:0:7}/worktree"
LAST_REPO_MARKER="/tmp/claude/${SESSION_ID:0:7}/last_repo"

failures=0

assert_recorded() {
    # Feed the hook a Bash <command> and compare the marker against <expected>.
    local label="$1"
    local cmd="$2"
    local expected="$3"

    rm --force -- "${MARKER}"
    jq --null-input --compact-output \
        --arg cmd "${cmd}" \
        --arg sid "${SESSION_ID}" \
        '{session_id: $sid, tool_name: "Bash", tool_input: {command: $cmd}}' |
        bash "${HOOK}"

    local actual=""
    if [[ -f "${MARKER}" ]]; then
        actual="$(cat -- "${MARKER}")"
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

assert_last_repo() {
    # Feed the hook an Edit of <file_path> and compare the last_repo marker against <expected>.
    local label="$1"
    local file_path="$2"
    local expected="$3"

    rm --force -- "${LAST_REPO_MARKER}"
    jq --null-input --compact-output \
        --arg path "${file_path}" \
        --arg sid "${SESSION_ID}" \
        '{session_id: $sid, tool_name: "Edit", tool_input: {file_path: $path}}' |
        bash "${HOOK}"

    local actual=""
    if [[ -f "${LAST_REPO_MARKER}" ]]; then
        actual="$(cat -- "${LAST_REPO_MARKER}")"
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

assert_enter_worktree() {
    # Feed the hook an EnterWorktree <tool_input> and <tool_response> and compare the marker against <expected>.
    local label="$1"
    local tool_input="$2"
    local tool_response="$3"
    local expected="$4"

    rm --force -- "${MARKER}"
    jq --null-input --compact-output \
        --argjson tool_input "${tool_input}" \
        --argjson tool_response "${tool_response}" \
        --arg sid "${SESSION_ID}" \
        '{session_id: $sid, tool_name: "EnterWorktree", tool_input: $tool_input, tool_response: $tool_response}' |
        bash "${HOOK}"

    local actual=""
    if [[ -f "${MARKER}" ]]; then
        actual="$(cat -- "${MARKER}")"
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

assert_enter_worktree "EnterWorktree create records the response path" \
    '{"name": "first"}' \
    "{\"worktreePath\": \"${SANDBOX}/repo/worktrees/first\", \"message\": \"Created worktree at “${SANDBOX}/repo/worktrees/first” on branch “first”.\"}" \
    "${SANDBOX}/repo/worktrees/first"
assert_enter_worktree "EnterWorktree switch without a response path records the input path" \
    "{\"path\": \"${SANDBOX}/repo/worktrees/second\"}" \
    '"Switched to worktree"' \
    "${SANDBOX}/repo/worktrees/second"
assert_enter_worktree "EnterWorktree to a missing path records nothing" \
    '{"name": "gone"}' \
    "{\"worktreePath\": \"${SANDBOX}/repo/worktrees/gone\"}" \
    ""

assert_recorded "worktree add records the new worktree" \
    "git worktree add ${SANDBOX}/repo/worktrees/first" "${SANDBOX}/repo/worktrees/first"
assert_recorded "worktree add skips the git -C path before it" \
    "git -C ${SANDBOX}/repo/worktrees/second worktree add ${SANDBOX}/repo/worktrees/first" "${SANDBOX}/repo/worktrees/first"
assert_recorded "command working in a worktree records it" \
    "W=${SANDBOX}/repo/worktrees/second; git -C \$W status" "${SANDBOX}/repo/worktrees/second"
assert_recorded "unexpanded variable path is skipped for a real one" \
    "R=${SANDBOX}/repo; ls \$R/worktrees/first ${SANDBOX}/repo/worktrees/second" "${SANDBOX}/repo/worktrees/second"
assert_recorded "missing worktree path records nothing" \
    "ls ${SANDBOX}/repo/worktrees/gone" ""
assert_recorded "command naming no worktree records nothing" \
    "git status" ""

assert_last_repo "edit in a plain repo records its root" \
    "${SANDBOX}/other/notes.md" "${SANDBOX}/other"
assert_last_repo "edit in a worktree records the worktree" \
    "${SANDBOX}/repo/worktrees/first/notes.md" "${SANDBOX}/repo/worktrees/first"
assert_last_repo "edit outside any repo records nothing" \
    "${SANDBOX}/loose/notes.md" ""

assert_bash_last_repo() {
    # Feed the hook a Bash <command> and compare the last_repo marker against <expected>.
    local label="$1"
    local cmd="$2"
    local expected="$3"

    rm --force -- "${LAST_REPO_MARKER}"
    jq --null-input --compact-output \
        --arg cmd "${cmd}" \
        --arg sid "${SESSION_ID}" \
        '{session_id: $sid, tool_name: "Bash", tool_input: {command: $cmd}}' |
        bash "${HOOK}"

    local actual=""
    if [[ -f "${LAST_REPO_MARKER}" ]]; then
        actual="$(cat -- "${LAST_REPO_MARKER}")"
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

assert_bash_last_repo "git -C in a plain repo records its root" \
    "git -C ${SANDBOX}/other status" "${SANDBOX}/other"
assert_bash_last_repo "quoted git -C path records its root" \
    "git -C \"${SANDBOX}/other\" status" "${SANDBOX}/other"
assert_bash_last_repo "git -C in a worktree records the worktree" \
    "git -C ${SANDBOX}/repo/worktrees/first status" "${SANDBOX}/repo/worktrees/first"
assert_bash_last_repo "git -C outside any repo records nothing" \
    "git -C ${SANDBOX}/loose status" ""
assert_bash_last_repo "git clone records the destination" \
    "git clone --branch main https://example.com/foo.git ${SANDBOX}/other 2>&1 | tail -2" "${SANDBOX}/other"
assert_bash_last_repo "command naming no repo records nothing" \
    "ls ${SANDBOX}/loose" ""

assert_marker_rewrite() {
    # Feed the hook a Bash <command> over a marker already holding <first>, and
    # compare whether the marker file was rewritten against <expected>.
    local label="$1"
    local cmd="$2"
    local first="$3"
    local expected="$4"

    printf '%s\n' "${first}" >"${MARKER}"

    # Backdate the marker, so a rewrite shows as a newer change time.
    touch -t 202001010000 -- "${MARKER}"
    local before
    before="$(stat --format='%Y' -- "${MARKER}")"
    jq --null-input --compact-output \
        --arg cmd "${cmd}" \
        --arg sid "${SESSION_ID}" \
        '{session_id: $sid, tool_name: "Bash", tool_input: {command: $cmd}}' |
        bash "${HOOK}"

    local actual="kept"
    if [[ "$(stat --format='%Y' -- "${MARKER}")" != "${before}" ]]; then
        actual="rewritten"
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

assert_marker_rewrite "same worktree leaves the marker untouched" \
    "git -C ${SANDBOX}/repo/worktrees/first status" "${SANDBOX}/repo/worktrees/first" "kept"
assert_marker_rewrite "different worktree rewrites the marker" \
    "git -C ${SANDBOX}/repo/worktrees/second status" "${SANDBOX}/repo/worktrees/first" "rewritten"

rm -r -- "/tmp/claude/${SESSION_ID:0:7}" "${SANDBOX}"

if [[ "${failures}" -eq 0 ]]; then
    echo "pass"
else
    echo "fail: ${failures}"
    exit 1
fi
