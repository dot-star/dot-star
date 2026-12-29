#!/usr/bin/env bash
# Record the worktree a Claude session just created with `git worktree add`.
#
# Git hands this hook the real path, however the command spelled it (a shell
# variable, a relative path, a script). `record_worktree_for_statusline.sh`
# reads only the command's text and keeps the same markers for later work.
#
# Runs in every repo as a global `post-checkout` hook that
# `script/post_install.sh` sets. Always succeeds, since git passes this hook's
# exit code on as the exit code of the command that ran it.
#
# Run: bash tools/version_control/record_worktree_when_git_adds_one.sh <previous_commit> <new_commit> <branch_flag>

set -u

previous_commit="${1:-}"

# Leave a checkout outside a Claude session, or one switching commits, unrecorded.
if [[ -z "${CLAUDE_CODE_SESSION_ID:-}" ]]; then
    exit 0
elif [[ ! "${previous_commit}" =~ ^0+$ ]]; then
    exit 0
fi

script_dir="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/is_scratch_repo.inc.sh"
source "${script_dir}/../../ai/files/Users/user/.claude/hooks/claude_session_dir.inc.sh"

# Succeed in a worktree added to a repo, not in the repo's own checkout, which `git clone` creates.
is_linked_worktree() {
    local git_dir
    git_dir="$(git rev-parse --path-format="absolute" --git-dir)"
    local common_dir
    common_dir="$(git rev-parse --path-format="absolute" --git-common-dir)"

    [[ "${git_dir}" != "${common_dir}" ]]
}

# Skip a test's scratch worktree, which would replace the one the session works in.
if ! is_linked_worktree; then
    exit 0
elif is_scratch_repo; then
    exit 0
fi

session_dir="$(claude_session_dir "${CLAUDE_CODE_SESSION_ID}")"
worktree="$(git rev-parse --show-toplevel)"

if mkdir -p "${session_dir}"; then
    printf '%s\n' "${worktree}" >"${session_dir}/worktree"
    printf '%s\n' "${worktree}" >"${session_dir}/last_repo"
fi

exit 0
