#!/usr/bin/env bash
#
# Hook for Write / Edit (PostToolUse): when the edited file sits in a repo's
# main checkout rather than a linked worktree, touch
# <git-common-dir>/claude-root-sessions/<session_id>, so a session that finds
# edits in root it didn't make can name the session behind them
# (ai/claude/list_root_sessions.sh reads the folder).
#
# The file stays empty: its mtime is the last edit and the session's name, pid
# and objective come from the live registry at read time, so none go stale.
# Writes made through Bash (`git config`, `sed -i`, a redirect) never reach this
# hook and go unrecorded.

set -euo pipefail

{
    IFS= read -r -d '' session_id
    IFS= read -r -d '' file_path
} < <(
    command jq \
        --raw-output0 \
        '.session_id // "", .tool_input.file_path // ""'
)

if [[ -z "${session_id}" ]]; then
    exit 0
elif [[ -z "${file_path}" ]]; then
    exit 0
fi

# Resolve symlinks first: a file reached through ~/.claude/ lives in dot-star.
real_dir="$(dirname -- "$(readlink --canonicalize -- "${file_path}")")"
if [[ ! -d "${real_dir}" ]]; then
    exit 0
fi

git_dirs="$(
    git -C "${real_dir}" rev-parse \
        --path-format="absolute" \
        --git-dir \
        --git-common-dir \
        2>/dev/null ||
        true
)"
git_dir="${git_dirs%%$'\n'*}"
common_dir="${git_dirs#*$'\n'}"

# Skip a file outside any repo and one in a linked worktree, whose git dir sits
# under the common dir's worktrees/ rather than being the common dir itself.
if [[ -z "${git_dirs}" ]]; then
    exit 0
elif [[ "${git_dir}" != "${common_dir}" ]]; then
    exit 0
fi

sessions_dir="${common_dir}/claude-root-sessions"
mkdir -p "${sessions_dir}"
touch "${sessions_dir}/${session_id//[^a-zA-Z0-9-]/}"
