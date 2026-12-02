#!/usr/bin/env bash
# Tests for check_commit_identity_is_real.sh.
#
# Drives each identity through the GIT_AUTHOR_*/GIT_COMMITTER_* env vars inside a
# scratch repo, so no run reads or writes this repo's config. Points TMPDIR away
# from that repo so the check treats it as real, except in the scratch-skip case.
#
# Run: bash tools/version_control/check_commit_identity_is_real_test.sh

set -u

# Drop the repo pointers git hands a hook, or `git -C <scratch> init` reinitializes the real repo as bare.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_PREFIX
unset GIT_WORK_TREE

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="${SCRIPT_DIR}/check_commit_identity_is_real.sh"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
repo="${work}/repo"
elsewhere="${work}/elsewhere"
mkdir -p "${repo}" "${elsewhere}"
git -C "${repo}" init --quiet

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

# Print the check's exit code for the given temp dir and author and committer identities.
check_exit_code_with_temp_dir() {
    local temp_dir="${1}"
    local author_name="${2}"
    local author_email="${3}"
    local committer_name="${4}"
    local committer_email="${5}"

    (
        cd "${repo}" || exit 2
        TMPDIR="${temp_dir}" \
            GIT_AUTHOR_NAME="${author_name}" \
            GIT_AUTHOR_EMAIL="${author_email}" \
            GIT_COMMITTER_NAME="${committer_name}" \
            GIT_COMMITTER_EMAIL="${committer_email}" \
            bash "${CHECK}" 2>/dev/null
        echo $?
    )
}

check "real identity passes" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Jane Doe" "jane@mail.test-free.org" "Jane Doe" "jane@mail.test-free.org")" \
    "0"
check "name containing test as part of a word passes" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Tester Smith" "tester@mail.org" "Tester Smith" "tester@mail.org")" \
    "0"
check "author named Test blocks" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Test" "jane@mail.org" "Jane Doe" "jane@mail.org")" \
    "1"
check "committer named test user blocks" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Jane Doe" "jane@mail.org" "test user" "jane@mail.org")" \
    "1"
check "example.com email blocks" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Jane Doe" "jane@Example.com" "Jane Doe" "jane@mail.org")" \
    "1"
check "example.com subdomain email blocks" \
    "$(check_exit_code_with_temp_dir "${elsewhere}" "Jane Doe" "jane@mail.org" "Jane Doe" "ci@build.example.com")" \
    "1"
check "test identity in a repo under the temp dir passes" \
    "$(check_exit_code_with_temp_dir "${work}" "Test" "test@example.com" "Test" "test@example.com")" \
    "0"
check "test identity with an unresolvable temp dir blocks" \
    "$(check_exit_code_with_temp_dir "${work}/missing" "Test" "test@example.com" "Test" "test@example.com")" \
    "1"

printf "\n%d passed, %d failed\n" "${passes}" "${fails}"
if ((fails > 0)); then
    exit 1
fi
