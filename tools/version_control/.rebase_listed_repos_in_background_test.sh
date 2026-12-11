#!/usr/bin/env bash
# Exercise the background `rbm` against throwaway repos: a clone behind its remote,
# then each case the run should skip, abort or stay quiet on, then the prompt hooks' entry and new-day detection.
# Usage:
#   $ bash tools/version_control/.rebase_listed_repos_in_background_test.sh [<checkout to test>]

set -euo pipefail

# Default to the checkout this script lives in.
checkout="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

source "${checkout}/tools/version_control/.aliases.sh" 2>/dev/null
source "${checkout}/tools/version_control/.rebase_listed_repos_in_background.sh"

scratch="$(command mktemp -d)"
trap 'rm -rf "${scratch}"' EXIT
scratch="$(builtin cd "${scratch}" && pwd -P)"

failures=0

check() {
    local label="${1}"
    local want="${2}"
    local got="${3}"

    if [[ "${want}" == "${got}" ]]; then
        echo "ok: ${label}"
    else
        echo "FAIL: ${label}: want \"${want}\", got \"${got}\""
        failures=$((failures + 1))
    fi
}

# Commit in a scratch repo without the global hooks, which would vet the throwaway identity.
commit_file() {
    local repo="${1}"
    local file="${2}"
    local content="${3}"

    echo "${content}" >"${repo}/${file}"
    git -C "${repo}" add -- "${file}"
    git \
        -C "${repo}" \
        -c core.hooksPath="/dev/null" \
        -c user.name="test" \
        -c user.email="test@example.com" \
        commit \
        --quiet \
        --message="Change ${file}"
}

# Expire the throttle stamp, so the next run in the repo isn't skipped as too recent.
expire_stamp() {
    local repo="${1}"

    local stamp_file
    stamp_file="$(git -C "${repo}" rev-parse --path-format=absolute --git-path "auto_rebase_last_run")"
    if [[ -f "${stamp_file}" ]]; then
        perl -e 'utime 0, 0, $ARGV[0]' "${stamp_file}"
    fi
}

head_of() {
    git -C "${1}" rev-parse HEAD
}

remote="${scratch}/remote.git"
upstream="${scratch}/upstream"
listed="${scratch}/listed"

git init --quiet --bare --initial-branch="master" "${remote}"
git clone --quiet "${remote}" "${upstream}" 2>/dev/null
git -C "${upstream}" checkout --quiet -b "master"
commit_file "${upstream}" "a.txt" "one"
git -C "${upstream}" push --quiet origin "master"
git clone --quiet "${remote}" "${listed}"

# Give the clone an identity, so `rbm` can replay a local commit on a machine with no global one.
git -C "${listed}" config "user.name" "test"
git -C "${listed}" config "user.email" "test@example.com"

# Pull a clone that fell behind its remote.
commit_file "${upstream}" "a.txt" "two"
git -C "${upstream}" push --quiet origin "master"
auto_rebase_repo "${listed}"
check "behind clone catches up" "$(head_of "${upstream}")" "$(head_of "${listed}")"

# Skip a repo pulled within the throttle window.
commit_file "${upstream}" "a.txt" "three"
git -C "${upstream}" push --quiet origin "master"
before="$(head_of "${listed}")"
auto_rebase_repo "${listed}"
check "throttled repo is skipped" "${before}" "$(head_of "${listed}")"

# Skip a repo whose tracked files carry edits.
expire_stamp "${listed}"
echo "edit" >>"${listed}/a.txt"
auto_rebase_repo "${listed}"
check "dirty repo is skipped" "${before}" "$(head_of "${listed}")"
git -C "${listed}" checkout --quiet -- "a.txt"

# Replay an unpushed local commit onto the remote's new commits.
expire_stamp "${listed}"
commit_file "${listed}" "b.txt" "local"
auto_rebase_repo "${listed}"
check "local commit sits on the remote's tip" "$(head_of "${upstream}")" "$(git -C "${listed}" rev-parse HEAD~1)"

# Abort a conflicting rebase and say so, leaving the repo as it was.
expire_stamp "${listed}"
commit_file "${upstream}" "a.txt" "upstream side"
git -C "${upstream}" push --quiet origin "master"
commit_file "${listed}" "a.txt" "listed side"
before="$(head_of "${listed}")"
message="$(auto_rebase_repo "${listed}" 2>&1)" && exit_code=0 || exit_code="${?}"
check "conflict returns failure" "1" "${exit_code}"
check "conflict leaves HEAD alone" "${before}" "$(head_of "${listed}")"
check "conflict leaves no rebase behind" "1" "$(auto_rebase_is_rebasing "${listed}" && echo 0 || echo 1)"
check "conflict is reported" "1" "$([[ "${message}" == *"conflict rebasing"* ]] && echo 1 || echo 0)"

# Stay quiet when the remote can't be reached.
git -C "${listed}" reset --quiet --hard "origin/master"
git -C "${listed}" remote set-url origin "${scratch}/missing.git"
expire_stamp "${listed}"
message="$(auto_rebase_repo "${listed}" 2>&1)" && exit_code=0 || exit_code="${?}"
check "unreachable remote succeeds" "0" "${exit_code}"
check "unreachable remote prints nothing" "" "${message}"

# Fire the prompt hook only when the shell enters a listed repo from outside it.
fired=()
auto_rebase_in_background() {
    fired+=("${1}")
}
auto_rebase_roots=("${listed}")
auto_rebase_previous_directory=""
auto_rebase_previous_physical_directory=""
mkdir "${listed}/sub"

builtin cd "${scratch}"
auto_rebase_on_prompt
check "first prompt fires nothing" "0" "${#fired[@]}"

builtin cd "${listed}"
auto_rebase_on_prompt
check "entering the repo fires" "1" "${#fired[@]}"

builtin cd "${listed}/sub"
auto_rebase_on_prompt
check "moving within the repo fires nothing" "1" "${#fired[@]}"

builtin cd "${scratch}"
auto_rebase_on_prompt
builtin cd "${listed}/sub"
auto_rebase_on_prompt
check "re-entering the repo at a subdirectory fires" "2" "${#fired[@]}"

ln -s "${listed}" "${scratch}/link"
builtin cd "${scratch}"
auto_rebase_on_prompt
builtin cd "${scratch}/link"
auto_rebase_on_prompt
check "entering through a symlink fires" "3" "${#fired[@]}"

# Fire every listed repo once at a shell's first prompt of a new day.
fake_today="2026-01-01"
auto_rebase_today() {
    echo "${fake_today}"
}
fired=()
auto_rebase_last_day="${fake_today}"

auto_rebase_on_new_day
check "same day fires nothing" "0" "${#fired[@]}"

fake_today="2026-01-02"
auto_rebase_on_new_day
check "new day fires" "1" "${#fired[@]}"

auto_rebase_on_new_day
check "later prompt the same day fires nothing" "1" "${#fired[@]}"

if [[ "${failures}" -ne 0 ]]; then
    echo "${failures} check(s) failed"
    exit 1
fi
echo "All checks passed"
