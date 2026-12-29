#!/usr/bin/env bash
# Tests for record_worktree_when_git_adds_one.sh.
#
# Drives real git commands in a scratch repo with the hook configured the way
# `script/post_install.sh` configures it. Points TMPDIR away from that repo so
# the hook treats it as real, except in the scratch-skip case.
#
# Run: bash tools/version_control/record_worktree_when_git_adds_one_test.sh

set -u

# Drop the repo pointers git hands a hook, or `git -C <scratch> init` reinitializes the real repo as bare.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_PREFIX
unset GIT_WORK_TREE

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/record_worktree_when_git_adds_one.sh"

work="$(cd "$(mktemp -d)" && pwd -P)"
session_id="wt$$-record-worktree-test"
session_dir="/tmp/claude/${session_id:0:7}"
trap 'rm -rf "${work}" "${session_dir}"' EXIT
repo="${work}/repo"
elsewhere="${work}/elsewhere"
mkdir -p "${repo}" "${elsewhere}"

git -C "${repo}" init --quiet
git \
    -C "${repo}" \
    -c user.name="test" \
    -c user.email="test@example.com" \
    commit \
    --allow-empty \
    --message "initial" \
    --quiet

passes=0
fails=0

check() {
    local label="${1}"
    local actual="${2}"
    local expected="${3}"

    if [ "${actual}" = "${expected}" ]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s\n" "${label}"
        diff <(echo "${expected}") <(echo "${actual}")
    fi
}

# Run git with the hook on, then print its exit code and each marker it left.
markers_after_git() {
    local temp_dir="${1}"
    local session="${2}"
    shift 2

    rm -rf "${session_dir}"
    TMPDIR="${temp_dir}" \
        CLAUDE_CODE_SESSION_ID="${session}" \
        git \
        -c hook.record-worktree.event="post-checkout" \
        -c hook.record-worktree.command="bash '${HOOK}'" \
        "$@" >/dev/null 2>&1
    echo "exit $?"

    local name
    for name in worktree last_repo; do
        if [[ -f "${session_dir}/${name}" ]]; then
            echo "${name} $(cat -- "${session_dir}/${name}")"
        fi
    done
}

recorded() {
    local worktree="${1}"

    echo "exit 0"
    echo "worktree ${worktree}"
    echo "last_repo ${worktree}"
}

check "added worktree is recorded" \
    "$(markers_after_git "${elsewhere}" "${session_id}" -C "${repo}" worktree add -b first "${work}/first")" \
    "$(recorded "${work}/first")"
check "worktree added by relative path is recorded in full" \
    "$(markers_after_git "${elsewhere}" "${session_id}" -C "${repo}" worktree add -b second ../second)" \
    "$(recorded "${work}/second")"
check "worktree path with a space is recorded" \
    "$(markers_after_git "${elsewhere}" "${session_id}" -C "${repo}" worktree add -b third "${work}/third tree")" \
    "$(recorded "${work}/third tree")"
check "branch switch in a worktree records nothing" \
    "$(markers_after_git "${elsewhere}" "${session_id}" -C "${work}/first" checkout -b fourth)" \
    "exit 0"
check "clone records nothing" \
    "$(markers_after_git "${elsewhere}" "${session_id}" clone "${repo}" "${work}/clone")" \
    "exit 0"
check "worktree added outside a Claude session records nothing" \
    "$(markers_after_git "${elsewhere}" "" -C "${repo}" worktree add -b fifth "${work}/fifth")" \
    "exit 0"
check "worktree under the temp dir records nothing" \
    "$(markers_after_git "${work}" "${session_id}" -C "${repo}" worktree add -b sixth "${work}/sixth")" \
    "exit 0"

printf "\n%d passed, %d failed\n" "${passes}" "${fails}"
if ((fails > 0)); then
    exit 1
fi
