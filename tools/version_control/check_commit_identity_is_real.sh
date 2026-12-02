#!/usr/bin/env bash
# Block a commit whose author or committer carries a test identity.
#
# A test that forgets to isolate its scratch repo can rewrite a real repo's
# `user.name`/`user.email`, after which every session commits as the test.
# Runs in every repo as a global `pre-commit` hook that `script/post_install.sh` sets.
#
# Run: bash tools/version_control/check_commit_identity_is_real.sh

set -u

fails=0

# Succeed when the repo sits under the temp dir `mktemp` uses, where tests commit as a test identity on purpose.
is_scratch_repo() {
    local repo_root
    repo_root="$(cd "$(git rev-parse --show-toplevel)" && pwd -P)"
    local temp_root
    temp_root="$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P)"

    # Treat an unresolvable temp dir as no scratch area, since an empty root would match every repo.
    if [[ -z "${temp_root}" ]]; then
        return 1
    elif [[ "${repo_root}/" == "${temp_root%/}/"* ]]; then
        return 0
    else
        return 1
    fi
}

if is_scratch_repo; then
    exit 0
fi

# Print why an identity line looks like a test's, or nothing when it looks real.
describe_test_identity() {
    local ident="$1"

    # Strip `git var`'s trailing timestamp and timezone, leaving `Name <email>`.
    local name_and_email="${ident% * *}"
    local name="${name_and_email% <*}"
    local email="${name_and_email##*<}"
    email="${email%>}"

    local lowercase_name
    lowercase_name="$(printf '%s' "${name}" | tr '[:upper:]' '[:lower:]')"
    local lowercase_email
    lowercase_email="$(printf '%s' "${email}" | tr '[:upper:]' '[:lower:]')"

    if [[ " ${lowercase_name} " =~ [^a-z]test[^a-z] ]]; then
        echo "name \"${name}\" contains the word \"test\""
    elif [[ "${lowercase_email}" == *"@example.com" ]]; then
        echo "email \"${email}\" is at example.com"
    elif [[ "${lowercase_email}" == *".example.com" ]]; then
        echo "email \"${email}\" is at an example.com subdomain"
    fi
}

# Report one role's identity when it looks like a test's.
check_role() {
    local role="$1"
    local ident="$2"

    local reason
    reason="$(describe_test_identity "${ident}")"
    if [[ -n "${reason}" ]]; then
        fails=$((fails + 1))
        echo "Commit ${role} looks like a test identity: ${reason}." >&2
    fi
}

check_role "author" "$(git var GIT_AUTHOR_IDENT)"
check_role "committer" "$(git var GIT_COMMITTER_IDENT)"

if ((fails > 0)); then
    echo "Check \`git config --show-origin --get-regexp '^user\\.'\` for a config a test rewrote." >&2
    exit 1
fi
