#!/usr/bin/env bash
# Tests for git_worktree_prune (`wtp`) in .aliases.sh: which worktrees and branches it removes and which it keeps.
#
# Runs each case in bash and, when installed, zsh, over a throwaway repo.
#
# Run: bash tools/bash/.aliases_worktree_prune_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ALIASES="${SCRIPT_DIR}/.aliases.sh"

# Resolve the temp dir, since macOS keeps it behind a symlink.
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${work}"' EXIT

# Name an author for every commit, since the bare git config here has none.
export GIT_AUTHOR_NAME="Sample Author"
export GIT_AUTHOR_EMAIL="sample@sample.invalid"
export GIT_COMMITTER_NAME="Sample Author"
export GIT_COMMITTER_EMAIL="sample@sample.invalid"

cat >"${work}/run.sh" <<'EOF'
if [[ -n "${BASH_VERSION:-}" ]]; then
    shopt -s expand_aliases
fi

source "${ALIASES}" >/dev/null 2>&1

git_worktree_prune
EOF

passes=0
fails=0

commit_line() {
    # Replace foo.txt with one line and commit it in the given checkout.
    local checkout="${1}"
    local text="${2}"

    echo "${text}" >"${checkout}/foo.txt"
    git -C "${checkout}" add -- "foo.txt"
    git -C "${checkout}" commit \
        --quiet \
        --message="${text}"
}

start_repo() {
    # Create a repo with one commit on master and a "topic" worktree beside it.
    repo="$(mktemp -d "${work}/repo.XXXXXX")"
    topic="${repo}/.worktrees/topic"

    git init \
        --quiet \
        --initial-branch="master" \
        "${repo}"
    echo ".worktrees/" >"${repo}/.gitignore"
    git -C "${repo}" add -- ".gitignore"
    commit_line "${repo}" "base"
    git -C "${repo}" worktree add \
        --quiet \
        -b "topic" \
        "${topic}"
}

land_topic_under_new_hash() {
    # Record the source hash in the message, so the copy never gets the original's own hash.
    git -C "${repo}" cherry-pick -x "topic" >/dev/null
}

check_topic() {
    # Prune the repo, then assert topic's worktree and branch are both "removed" or both "kept".
    local label="${1}"
    local expected_state="${2}"
    local expected="worktree ${expected_state}, branch ${expected_state}"
    local worktree_state="removed"
    local branch_state="removed"
    local output

    output="$(cd "${repo}" && "${shell_name}" "${work}/run.sh" 2>&1)" || true

    if [[ -d "${topic}" ]]; then
        worktree_state="kept"
    fi

    if git -C "${repo}" rev-parse \
        --quiet \
        --verify \
        "refs/heads/topic" >/dev/null; then
        branch_state="kept"
    fi

    local actual="worktree ${worktree_state}, branch ${branch_state}"

    if [[ "${actual}" == "${expected}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s: %s\n" "${shell_name}" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s: %s\n" "${shell_name}" "${label}"
        printf "        wanted: %s\n" "${expected}"
        printf "        got:    %s\n" "${actual}"
        printf "%s\n" "${output}"
    fi
}

for shell_name in "bash" "zsh"; do
    if ! command -v "${shell_name}" >/dev/null; then
        printf "  SKIP  %s is not installed\n" "${shell_name}"
        continue
    fi

    start_repo
    commit_line "${topic}" "topic"
    git -C "${repo}" merge \
        --ff-only \
        --quiet \
        "topic"
    check_topic "fast-forwarded branch" "removed"

    start_repo
    commit_line "${topic}" "topic"
    land_topic_under_new_hash
    check_topic "branch landed under a new hash" "removed"

    start_repo
    commit_line "${topic}" "topic"
    land_topic_under_new_hash
    commit_line "${repo}" "later edit"
    check_topic "landed branch whose lines master edited since" "removed"

    start_repo
    commit_line "${topic}" "topic"
    land_topic_under_new_hash
    commit_line "${topic}" "unlanded"
    check_topic "branch with one of two commits landed" "kept"

    start_repo
    commit_line "${topic}" "topic"
    commit_line "${repo}" "other"
    check_topic "unlanded branch that conflicts with master" "kept"

    start_repo
    commit_line "${topic}" "topic"
    land_topic_under_new_hash
    commit_line "${repo}" "later edit"
    echo "pending" >"${topic}/foo.txt"
    check_topic "landed branch with an uncommitted edit" "kept"

    # Land the branch's plain commit, leaving work only its merge commit holds.
    start_repo
    commit_line "${topic}" "topic"
    land_topic_under_new_hash
    commit_line "${repo}" "later edit"
    git -C "${topic}" merge --quiet "master" >/dev/null 2>&1 || true
    commit_line "${topic}" "resolved by hand"
    check_topic "branch whose merge commit holds its own edit" "kept"

    # Indent the same line differently on each side.
    start_repo
    commit_line "${topic}" "        topic"
    commit_line "${repo}" "    topic"
    check_topic "branch that differs from master only in whitespace" "kept"

    # Add a binary file under the same name with different bytes on each side.
    start_repo
    printf "\0topic" >"${topic}/foo.bin"
    git -C "${topic}" add -- "foo.bin"
    commit_line "${topic}" "same line"
    printf "\0other" >"${repo}/foo.bin"
    git -C "${repo}" add -- "foo.bin"
    commit_line "${repo}" "same line"
    check_topic "branch that differs from master only in a binary file" "kept"
done

printf "\n%d passed, %d failed\n" "${passes}" "${fails}"
[[ "${fails}" -eq 0 ]]
