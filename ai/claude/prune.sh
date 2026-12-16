#!/usr/bin/env bash

# Prune Claude sessions.
#
# Scans ~/.claude/projects/*/*.jsonl and removes any session that is one of:
#   - marked done by the model: /tmp/claude/prune_marks/<session-id> exists
#     (written when the user picks the `[x]` close option), or
#   - tagged with a customTitle in the target list (set via /rename), or
#   - a print-mode transcript (one-shot `claude --print` run, e.g. from `cgc`
#     or `ask`), identified by a queue-operation ahead of its first user event.
# A mark is removed along with its session, and any orphan the session left
# running (e.g. a server run from its scratchpad) is killed and logged to
# ~/.claude/prune.log.
# A state dir under /tmp/claude goes once no transcript or live registry entry
# names its session and nothing in it has changed for a few days, unless a git
# repo in it holds commits no remote has.

set -euo pipefail

printf '🟡 Pruning Claude sessions...'

target_titles=("delete" "del" "d" "tmp")
projects_dir="${HOME}/.claude/projects"
live_sessions_dir="${HOME}/.claude/sessions"
state_dirs_root="/tmp/claude"

# Keep a finished session's files (screenshots, review rounds) as long as /tmp
# kept them before the state moved out of it.
state_dir_grace_days=3

# Keep the marks outside ~/.claude: Claude Code treats .claude as a protected
# path and prompts on every write there, whatever the allow rules say.
marks_dir="/tmp/claude/prune_marks"

# Keep the kills on disk: prune runs in a window that closes right after.
log_file="${HOME}/.claude/prune.log"

# Rotate past this size into a single prune.log.1, so the log never grows unbounded.
log_max_bytes=$((1024 * 1024))

if [[ ! -d "${projects_dir}" ]]; then
    printf '\r\033[K'
    echo "Error: ${projects_dir} does not exist"
    exit 1
fi

rotate_log() {
    local size
    if [[ ! -f "${log_file}" ]]; then
        return 0
    fi

    size="$(wc -c <"${log_file}")"
    if ((size > log_max_bytes)); then
        mv "${log_file}" "${log_file}.1"
    fi
}

rotate_log

is_target_title() {
    local candidate="${1}"
    local target
    for target in "${target_titles[@]}"; do
        if [[ "${candidate}" == "${target}" ]]; then
            return 0
        fi
    done
    return 1
}

# Echo the mark path for a transcript: the session id is the file's basename.
mark_for() {
    local file="${1}"
    local session_id
    session_id="$(basename "${file}" .jsonl)"
    printf '%s/%s' "${marks_dir}" "${session_id}"
}

# True if the model marked the session done via the `[x]` close option.
is_marked_done() {
    local file="${1}"
    [[ -f "$(mark_for "${file}")" ]]
}

# True if the file is a `claude --print` transcript (not a resumable session).
is_print_mode_transcript() {
    local file="${1}"
    local first_type

    # Find the first queue-operation or user event rather than reading line 1,
    # so header lines Claude Code adds ahead of them (session-owner) don't hide it.
    first_type="$(
        {
            grep \
                --max-count=1 \
                -e '"type":"queue-operation"' \
                -e '"type":"user"' \
                "${file}" 2>/dev/null ||
                true
        } |
            \jq -r '.type // empty' 2>/dev/null
    )"
    if [[ "${first_type}" == "queue-operation" ]]; then
        return 0
    fi
    return 1
}

# True if the file is a resumable session, i.e. carries at least one main-thread
# (non-sidechain) event. Subagent transcripts are entirely sidechain, so they
# never match; this counts the same sessions the `claude --resume` picker lists.
is_resumable_session() {
    local file="${1}"
    grep -q '"isSidechain":false' "${file}" 2>/dev/null
}

# Kill orphans a pruned session left running (a bare `&` server gets
# reparented to launchd). Require parent 1, so a live session's children and
# an editor open on its files survive.
kill_session_processes() {
    local file="${1}"
    local session_id
    local pid
    local parent_pid
    local command_line
    session_id="$(basename "${file}" .jsonl)"

    # Match the id as a path segment, so `claude --resume <id>` never matches.
    while IFS= read -r pid; do
        parent_pid="$(ps -o ppid= -p "${pid}" || true)"
        if [[ "${parent_pid// /}" == "1" ]]; then
            command_line="$(ps -o args= -p "${pid}" || true)"

            # Clear the progress line so the log line starts at column 0.
            printf '\r\033[K🔪 Killing orphan %s of session %s: %s\n' "${pid}" "${session_id}" "${command_line}"
            printf '%s Killing orphan %s of session %s: %s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "${pid}" "${session_id}" "${command_line}" >>"${log_file}"
            kill "${pid}" || true
        fi
    done < <(pgrep -f "/${session_id}/" || true)
}

# Remove a transcript along with its <session-id>/ dir (subagent transcripts, tool results).
remove_session() {
    local file="${1}"
    rm "${file}"
    rm -rf -- "${file%.jsonl}"
}

# True if the name is a session id, so a sibling dir like memory/ never matches.
is_session_id() {
    local name="${1}"
    local hex="[0-9a-fA-F]"
    local block4="${hex}${hex}${hex}${hex}"
    [[ "${name}" == ${block4}${block4}"-"${block4}"-"${block4}"-"${block4}"-"${block4}${block4}${block4} ]]
}

# Remove each session dir whose transcript is gone, left by prunes that predate remove_session.
remove_orphan_session_dirs() {
    local dir
    for dir in "${projects_dir}"/*/*/; do
        dir="${dir%/}"
        if ! is_session_id "$(basename "${dir}")"; then
            continue
        fi

        if [[ ! -f "${dir}.jsonl" ]]; then
            rm -rf -- "${dir}"
        fi
    done
}

# True if the name is a short session id, so a shared dir like prune_marks/ never matches.
is_short_session_id() {
    local name="${1}"
    local hex="[0-9a-f]"
    [[ "${name}" == ${hex}${hex}${hex}${hex}${hex}${hex}${hex} ]]
}

# True if a transcript or the live-session registry still names a session starting with the short id.
is_known_session() {
    local short_id="${1}"
    if compgen -G "${projects_dir}/*/${short_id}*.jsonl" >/dev/null; then
        return 0
    elif grep \
        --quiet \
        --fixed-strings \
        "\"sessionId\":\"${short_id}" \
        "${live_sessions_dir}"/*.json 2>/dev/null; then
        return 0
    fi
    return 1
}

# True if anything in the dir changed within the grace period.
was_recently_changed() {
    local dir="${1}"
    [[ -n "$(find "${dir}" -mtime "-${state_dir_grace_days}" -print -quit)" ]]
}

# True if the repo has a remote and holds a branch commit none of its remotes
# has. Keep an unreadable repo too: a half-deleted clone may still be recoverable.
has_unpushed_commits() {
    local repo="${1}"
    local remotes
    local unpushed

    if ! remotes="$(git -C "${repo}" remote 2>/dev/null)"; then
        return 0
    elif [[ -z "${remotes}" ]]; then
        # Skip a repo with no remote, a scratch repo with nowhere to push.
        return 1
    elif ! unpushed="$(
        git -C "${repo}" log \
            --branches \
            --not \
            --remotes \
            --max-count=1 \
            --format="%H" \
            2>/dev/null
    )"; then
        return 0
    fi

    [[ -n "${unpushed}" ]]
}

# True if any git repo in the dir holds unpushed commits, logging the first one found.
holds_unpushed_commits() {
    local dir="${1}"
    local git_entry
    local repo

    while IFS= read -r -d '' git_entry; do
        repo="$(dirname "${git_entry}")"
        if has_unpushed_commits "${repo}"; then
            printf '%s Keeping state dir %s: unpushed work in %s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "${dir}" "${repo}" >>"${log_file}"
            return 0
        fi
    done < <(find "${dir}" -name ".git" -prune -print0)
    return 1
}

# Remove each session-scoped state dir whose session is gone. The state lives
# outside /tmp, so no OS sweep clears it; a plain /exit never marks it for prune.
remove_orphan_state_dirs() {
    local dir
    local short_id
    for dir in "${state_dirs_root}"/*/; do
        dir="${dir%/}"
        short_id="$(basename "${dir}")"
        if ! is_short_session_id "${short_id}"; then
            continue
        elif is_known_session "${short_id}"; then
            continue
        elif was_recently_changed "${dir}"; then
            continue
        elif holds_unpushed_commits "${dir}"; then
            continue
        fi

        rm -rf -- "${dir}"
    done
}

pruned=0
remaining=0
sessions=0

# Scan only top-level transcripts; subagent ones under <session-id>/ go with their session.
while IFS= read -r -d '' file; do
    # Pre-filter with grep so jq parses only the last match, not the whole transcript.
    title="$(
        { grep '"type":"custom-title"' "${file}" 2>/dev/null || true; } |
            tail -n 1 |
            \jq -r '.customTitle // empty'
    )"
    if is_marked_done "${file}"; then
        kill_session_processes "${file}"
        remove_session "${file}"
        rm "$(mark_for "${file}")"
        pruned=$((pruned + 1))
    elif is_target_title "${title}"; then
        kill_session_processes "${file}"
        remove_session "${file}"
        pruned=$((pruned + 1))
    elif is_print_mode_transcript "${file}"; then
        kill_session_processes "${file}"
        remove_session "${file}"
        pruned=$((pruned + 1))
    else
        remaining=$((remaining + 1))
        if is_resumable_session "${file}"; then
            sessions=$((sessions + 1))
        fi
    fi
done < <(
    find "${projects_dir}" \
        -mindepth 2 \
        -maxdepth 2 \
        -type f \
        -name '*.jsonl' \
        -print0
)

remove_orphan_session_dirs
remove_orphan_state_dirs

printf '\r\033[K\033[90m⚪️ Pruning Claude sessions... done (%d pruned, %d remaining, %d sessions)\033[0m\n' "${pruned}" "${remaining}" "${sessions}"
