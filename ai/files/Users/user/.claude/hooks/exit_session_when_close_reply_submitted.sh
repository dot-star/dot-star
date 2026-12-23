#!/usr/bin/env bash
#
# UserPromptSubmit hook: close the session the moment a bare `x` or `xx` is
# submitted, when the close owes no work, so the window goes without waiting on
# a model reply. An `x` from a session holding a git worktree still reaches the
# model, since it lands the worktree first. So does an `x` or `xx` sent while a turn is still
# running, so the close waits for that turn's work. So does an `x` that would
# strand commits GitHub only takes through a pull request, so the close Stop
# hook can block it. Writes the prune mark the model would have, so prune.sh
# still sweeps the session.
#
# A bare `z` closes the same way from anywhere, worktree included, but writes
# no prune mark, so the worktree and the session both stay for a later resume.
# Closing here also skips the keep-or-remove worktree dialog `/exit` shows. A
# `z` sent mid-turn writes a close mark instead, which the close Stop hook
# honors once the turn ends; any other prompt clears that mark. A `z` picking a
# `[z]` option the last reply offered reaches the model instead.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/exit_session.inc.sh"

# Read every field in one jq call, since the hook runs on every prompt. Split
# on NUL so a multi-line prompt survives.
{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' session_id
    IFS= read -r -d '' cwd
    IFS= read -r -d '' transcript_path
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // "", .cwd // "", .transcript_path // ""'
)

# Succeed when the session sits in a linked worktree, whose git dir differs
# from the repo's common one.
is_inside_worktree() {
    local git_dirs
    local git_dir
    local common_dir

    # Treat a missing or non-repo cwd as outside, e.g. a worktree a land already tore down.
    if ! git_dirs=$(
        git -C "${cwd}" rev-parse \
            --path-format="absolute" \
            --absolute-git-dir \
            --git-common-dir \
            2>/dev/null
    ); then
        return 1
    fi

    {
        read -r git_dir
        read -r common_dir
    } <<<"${git_dirs}"
    [[ "${git_dir}" != "${common_dir}" ]]
}

# Succeed when a tool call in this session touched a `.claude/worktrees/` path
# that's still on disk. Catch a worktree made in another repo than the cwd's,
# which the cwd check can't see.
is_holding_worktree() {
    local path

    while IFS= read -r -d '' path; do
        return 0
    done < <(print_held_worktrees "${transcript_path}")

    return 1
}

# Succeed when a repo the session worked in holds commits a close would strand.
is_stranding_commits() {
    local unshipped

    unshipped=$(describe_session_unshipped_commits "${cwd}" "${transcript_path}")
    [[ -n "${unshipped}" ]]
}

# Succeed when the prompt closes the session without any work left for the model.
is_close_owing_no_work() {
    if [[ "${turn_before}" == "open" ]]; then
        return 1
    elif [[ "${turn_before}" == "blocked" ]]; then
        return 1
    elif [[ "${reply}" == "xx" ]]; then
        return 0
    elif [[ "${reply}" == "z" ]]; then
        return 0
    elif [[ "${reply}" != "x" ]]; then
        return 1
    elif is_inside_worktree; then
        return 1
    elif is_holding_worktree; then
        return 1
    elif is_stranding_commits; then
        return 1
    else
        return 0
    fi
}

if [[ -z "${session_id}" ]]; then
    exit 0
fi

# Trim surrounding whitespace and fold case, since a dictated prompt capitalizes at will.
reply=$(printf '%s' "${prompt}" | tr '[:upper:]' '[:lower:]')
reply="${reply#"${reply%%[![:space:]]*}"}"
reply="${reply%"${reply##*[![:space:]]}"}"

# Check for a running turn before opening this prompt's own; the close Stop
# hook closes it. Any prompt arriving mid-turn joins that turn.
turn_before=$(describe_turn "${session_id}")

mkdir --parents -- "${open_turns_dir}"
: >"${open_turns_dir}/${session_id}"

# Clear any close mark first, so a later prompt cancels a mid-turn `z` and a
# resumed session never inherits one.
close_mark="${close_marks_dir}/${session_id}"
rm --force -- "${close_mark}"

# Leave a `z` to the model when it picks an offered option. Skip the check
# mid-turn, when the prompt that opened the turn already answered the offer.
if [[ "${reply}" == "z" && "${turn_before}" != "open" ]]; then
    if is_offered_option "z" "${transcript_path}"; then
        exit 0
    fi
fi

# Defer a mid-turn `z` to the turn's end, since closing now would cut its work short.
if [[ "${reply}" == "z" ]]; then
    if [[ "${turn_before}" == "open" || "${turn_before}" == "blocked" ]]; then
        mkdir --parents -- "${close_marks_dir}"
        : >"${close_mark}"
        exit 0
    fi
fi

if ! is_close_owing_no_work; then
    exit 0
fi

# Leave the prompt to the model when no claude ancestor turns up, so the `x`
# isn't swallowed without a close.
claude_pid=$(find_claude_pid)
if [[ -z "${claude_pid}" ]]; then
    exit 0
fi

# Skip the prune mark for `z`, which keeps the session for a later resume.
if [[ "${reply}" != "z" ]]; then
    mkdir --parents -- "${prune_marks_dir}"
    : >"${prune_marks_dir}/${session_id}"
fi

log_session_close "bare ${prompt}" "${session_id}" "${cwd}" "${transcript_path}" "${turn_before}"
mark_close_requested
leave_full_screen_space "${session_id}" "${claude_pid}"

# Stop the prompt before it reaches the model. Use `continue: false` over
# `decision: "block"`, since a block puts the typed prompt back in the input.
command jq \
    --null-input \
    --compact-output \
    '{continue: false, stopReason: "Closing session."}'
rm --force -- "${open_turns_dir}/${session_id}"
kill -TERM "${claude_pid}"
