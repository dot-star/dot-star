#!/usr/bin/env bash
# Exercise report_wrongly_bare_repo.sh against throwaway repos: a checkout
# marked bare and its linked worktrees get reported, every other repo shape
# stays silent.
# Usage:
#   $ bash tools/version_control/report_wrongly_bare_repo_test.sh

set -euo pipefail

# Unset the hook variables, so a run from a pre-commit hook in a worktree can't re-init the real repo.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_WORK_TREE

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/report_wrongly_bare_repo.sh"

root="$(command mktemp -d)"
trap 'rm -rf "${root}"' EXIT

failures=0

# Name what the script printed: nothing, the fix or anything else.
describe_output() {
    local output="$1"

    if [[ -z "${output}" ]]; then
        echo "silent"
    elif [[ "${output}" == *"config core.bare false"* ]]; then
        echo "fix"
    else
        echo "other: ${output}"
    fi
}

# Run the script on one directory and compare its exit code and output against the expected "<code>:<output>".
expect() {
    local name="$1"
    local directory="$2"
    local expected="$3"
    local output
    local code
    local actual

    if output="$(bash "${script}" "${directory}")"; then
        code=0
    else
        code=$?
    fi

    actual="${code}:$(describe_output "${output}")"
    if [[ "${actual}" == "${expected}" ]]; then
        echo "ok   ${name}"
    else
        echo "FAIL ${name}: got \"${actual}\", expected \"${expected}\""
        failures=$((failures + 1))
    fi
}

git init \
    --quiet \
    --initial-branch=master \
    "${root}/repo"
git -C "${root}/repo" \
    -c user.name="Tester" \
    -c user.email="tester@localhost" \
    commit \
    --allow-empty \
    --quiet \
    --message "init"
git -C "${root}/repo" worktree add \
    --quiet \
    "${root}/linked"
git init \
    --quiet \
    --bare \
    "${root}/remote.git"
mkdir "${root}/plain"

expect "healthy checkout" "${root}/repo" "0:silent"
expect "healthy linked worktree" "${root}/linked" "0:silent"
expect "real bare repo" "${root}/remote.git" "0:silent"
expect "directory outside any repo" "${root}/plain" "0:silent"

git -C "${root}/repo" config core.bare true

expect "checkout marked bare" "${root}/repo" "1:fix"
expect "linked worktree of a checkout marked bare" "${root}/linked" "1:fix"
expect "real bare repo beside it" "${root}/remote.git" "0:silent"

# Point GIT_DIR at the broken repo, as a hook would, to prove the script reads the directory it was given.
GIT_DIR="${root}/repo/.git" expect "inherited GIT_DIR ignored" "${root}/plain" "0:silent"

if [[ "${failures}" -gt 0 ]]; then
    echo "${failures} failed"
    exit 1
fi

echo "all passed"
