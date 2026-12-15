#!/usr/bin/env bash
#
# SessionStart hook: create the session-scoped tmp dir and tell the model to
# write temporary files there instead of /tmp directly. The dir name abbreviates
# the session id git-short style (see claude_session_dir.inc.sh).
#
# Keep the state itself under ~/.local/state/claude, with /tmp/claude a symlink
# to it: macOS's nightly tmp_cleaner deletes /tmp files untouched for 3 days,
# which wiped an idle session's objective, but it never follows a symlink.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/claude_session_dir.inc.sh"

state_root="${XDG_STATE_HOME:-${HOME}/.local/state}/claude"
link_path="/tmp/claude"

# Succeed for anything at the path, a dangling symlink included.
path_exists() {
    [[ -e "${1}" || -L "${1}" ]]
}

# Succeed for a dir that isn't a symlink to one.
is_real_dir() {
    [[ -d "${1}" && ! -L "${1}" ]]
}

# Move each entry of `source_dir` into `target_dir`, descending into a dir both
# hold so neither side's files get dropped; skip a file both hold.
merge_into() {
    local source_dir="${1}"
    local target_dir="${2}"
    local entry
    local target

    for entry in "${source_dir}"/* "${source_dir}"/.[!.]*; do
        target="${target_dir}/${entry##*/}"

        # Skip a pattern that matched nothing, which bash leaves as is.
        if ! path_exists "${entry}"; then
            continue
        elif ! path_exists "${target}"; then
            mv -- "${entry}" "${target}"
        elif is_real_dir "${entry}" && is_real_dir "${target}"; then
            merge_into "${entry}" "${target}"
        fi
    done
}

# Point /tmp/claude at the state root, folding in a real dir left there (from
# before the move, or recreated after a reboot cleared /tmp).
link_state_root() {
    local parked="${link_path}.parked.$$"

    mkdir -p "${state_root}"
    if [[ -L "${link_path}" ]]; then
        return 0
    elif ! path_exists "${link_path}"; then
        ln -s -- "${state_root}" "${link_path}" || true
        return 0
    elif ! mv -- "${link_path}" "${parked}"; then
        # Leave the fold to whichever session start parked the dir first.
        return 0
    fi

    # Link right after parking, so a live session's next write lands in the state root.
    ln -s -- "${state_root}" "${link_path}" || true
    merge_into "${parked}" "${state_root}"
    rm -rf -- "${parked}"
}

link_state_root

session_id=$(command jq --raw-output '.session_id // empty')
dir=$(claude_session_dir "${session_id}")
if [ -z "${dir}" ]; then
    exit 0
fi

mkdir -p "${dir}"

# Link the harness scratchpad inside the session dir so `!o` reaches both. Match
# the full id; the project segment changes in a worktree. Layout is undocumented.
shopt -s nullglob
scratchpads=("/private/tmp/claude-$(id -u)"/*/"${session_id}"/scratchpad)
if [ "${#scratchpads[@]}" -eq 1 ]; then
    ln -sfn "${scratchpads[0]}" "${dir}/scratchpad"
fi

command jq -nc --arg dir "${dir}" \
    '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:("Session-scoped tmp directory: "+$dir+" \u2014 use this for any temporary files instead of /tmp directly.")}}'
