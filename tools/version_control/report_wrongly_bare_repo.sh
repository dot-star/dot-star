#!/usr/bin/env bash
#
# Report a checkout whose repo is marked bare, the state a path-less
# `git init --bare` leaves behind when it runs under a hook's inherited
# GIT_DIR. Every git command needing a work tree then fails with "this
# operation must be run in a work tree", which never names the cause.
# Print the fix on stdout and exit 1 when the repo holding the directory is
# wrongly bare; stay silent and exit 0 otherwise, outside a repo included.
# Usage:
#   $ report_wrongly_bare_repo.sh <directory>

set -euo pipefail

directory="$1"

# Unset the hook variables, so the check reads the directory's repo rather than the one a caller's hook points at.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_WORK_TREE

# Resolve the shared repo, so a linked worktree reports its main checkout too.
common_dir="$(
    git -C "${directory}" rev-parse \
        --path-format=absolute \
        --git-common-dir 2>/dev/null ||
        true
)"
if [[ -z "${common_dir}" ]]; then
    exit 0

# Skip a real bare repo: only a checkout keeps its repo in a dir named `.git`.
elif [[ "$(basename -- "${common_dir}")" != ".git" ]]; then
    exit 0
fi

is_bare="$(
    git --git-dir="${common_dir}" config \
        --bool \
        --get "core.bare" ||
        true
)"
if [[ "${is_bare}" != "true" ]]; then
    exit 0
fi

checkout="$(dirname -- "${common_dir}")"
echo "🔴 \"${checkout}\" is marked bare, so git commands needing a work tree fail there. Fix: git -C \"${checkout}\" config core.bare false"
exit 1
