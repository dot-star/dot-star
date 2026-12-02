# Helpers for the hooks that close a claude session once it's marked for prune:
# find the session's claude process, leave its full-screen Space and tell
# claude_run (ai/.aliases.sh) the coming SIGTERM was asked for. Source this;
# don't execute it.

prune_marks_dir="/tmp/claude/prune_marks"
# Hold one file per session a mid-turn `z` asked to close at turn end without
# pruning; the close Stop hook deletes it as it closes the session.
close_marks_dir="/tmp/claude/close_marks"
# Hold one file per session whose turn is still running, so a bare `x` sent
# mid-turn waits for that turn's work instead of killing it.
open_turns_dir="/tmp/claude/open_turns"
# Read the session's state word (busy, decision, ready) from announce_window_state.py.
session_state_dir="/tmp/claude-state-hook"
# Keep the close log outside the transcript, since prune.sh deletes that.
close_log="${HOME}/.claude/session_close.jsonl"
# Rotate past this size into a single .1 file, so the log never grows unbounded.
close_log_max_bytes=$((1024 * 1024))
# Read only the transcript's tail, since a long session runs to megabytes.
close_log_transcript_lines=400

# Print the nearest `claude` ancestor's pid, or nothing when there is none.
# Walk up from the parent rather than trusting it, since a hook may run under a
# `sh -c` wrapper. Return nonzero when a lookup fails, since a command
# substitution drops `set -e` and would otherwise end the walk quietly.
find_claude_pid() {
    local pid="${PPID}"
    local comm

    while [[ "${pid}" -gt 1 ]]; do
        comm=$(ps -o comm= -p "${pid}") || return 1
        if [[ "${comm##*/}" == "claude" ]]; then
            echo "${pid}"
            return 0
        fi

        pid=$(ps -o ppid= -p "${pid}" | tr -d ' ') || return 1
    done
}

# Print each `.claude/worktrees/` path a tool call in the transcript touched,
# removed ones included, NUL-terminated, or nothing when the transcript is gone.
print_touched_worktrees() {
    local transcript_path="$1"

    if [[ ! -f "${transcript_path}" ]]; then
        return 0
    fi

    command jq \
        --raw-output0 \
        'select(.type == "assistant")
        | .message.content[]?
        | select(.type == "tool_use")
        | .input
        | ..
        | strings
        | scan("/[^\\s\"]*/\\.claude/worktrees/[A-Za-z0-9._-]+")' \
        -- "${transcript_path}" 2>/dev/null
}

# Print each `.claude/worktrees/` path a tool call in the transcript touched
# that's still on disk, NUL-terminated, or nothing when the transcript is gone.
print_held_worktrees() {
    local transcript_path="$1"
    local path

    while IFS= read -r -d '' path; do
        if [[ -d "${path}" ]]; then
            printf '%s\0' "${path}"
        fi
    done < <(print_touched_worktrees "${transcript_path}")
}

# Print the session's turn: "open" while running, "blocked" once a Stop hook
# sent Claude back to work, "closed" once it ended, "none" before any prompt.
# Compare at prompt time, after every parallel Stop hook has written its record.
describe_turn() {
    local session_id="$1"
    local turn_file="${open_turns_dir}/${session_id}"
    local blocked_file="${session_state_dir}/${session_id}.stop_blocked"
    local closed_by
    local blocked_by=""

    if [[ ! -e "${turn_file}" ]]; then
        echo "none"
        return 0
    fi

    closed_by=$(<"${turn_file}")
    if [[ -f "${blocked_file}" ]]; then
        blocked_by=$(<"${blocked_file}")
    fi

    if [[ -z "${closed_by}" ]]; then
        echo "open"
    elif [[ "${closed_by}" == "${blocked_by}" ]]; then
        echo "blocked"
    else
        echo "closed"
    fi
}

# Print the stop's fingerprint exactly as announce_window_state_records.py's
# stop_fingerprint does, so it matches that hook's blocked-stop record.
stop_fingerprint() {
    local last_message="$1"
    local digest

    digest=$(
        printf '%s' "${last_message}" |
            shasum --algorithm 256
    )
    echo "${digest%% *}"
}

# Touch the marker claude_run exports, since SIGTERM restores the terminal just
# as Ctrl+D does but exits 143.
mark_close_requested() {
    if [[ -n "${CLAUDE_RUN_CLOSE_REQUESTED_MARKER:-}" ]]; then
        touch -- "${CLAUDE_RUN_CLOSE_REQUESTED_MARKER}"
    fi
}

# Append one JSON line per close: what closed it, when the mark landed, the
# tree's uncommitted paths, each worktree the session still holds and the last
# exchange. A dirty tree or an unlanded worktree beside a reply still waiting
# on the user marks a close that came too early.
log_session_close() {
    local trigger="$1"
    local session_id="$2"
    local cwd="$3"
    local transcript_path="$4"
    local turn="$5"

    # Close the session anyway; a broken log line costs less than a stuck one.
    if ! write_session_close_entry "${trigger}" "${session_id}" "${cwd}" "${transcript_path}" "${turn}" 2>/dev/null; then
        true
    fi
}

write_session_close_entry() {
    local trigger="$1"
    local session_id="$2"
    local cwd="$3"
    local transcript_path="$4"
    local turn="$5"
    local mark="${prune_marks_dir}/${session_id}"
    local mark_written=""
    local state=""
    local uncommitted=""
    local held_worktrees
    local filter
    local size

    if [[ -e "${mark}" ]]; then
        mark_written=$(date -r "${mark}" '+%Y-%m-%dT%H:%M:%S')
    fi

    # Record the turn and state words too, since an open turn or a busy state marks a close that cut work short.
    if [[ -f "${session_state_dir}/${session_id}.state" ]]; then
        state=$(<"${session_state_dir}/${session_id}.state")
    fi

    if [[ -d "${cwd}" ]]; then
        if ! uncommitted=$(git -C "${cwd}" status --porcelain 2>/dev/null); then
            uncommitted=""
        fi
    fi

    held_worktrees=$(describe_held_worktrees "${transcript_path}")

    if [[ -f "${close_log}" ]]; then
        size=$(wc -c <"${close_log}")
        if ((size > close_log_max_bytes)); then
            mv -- "${close_log}" "${close_log}.1"
        fi
    fi

    filter=$(
        cat <<'JQ'
# Pull a turn's typed text, skipping tool calls and their results.
def text_of: .message.content
    | if type == "string" then . else map(select(.type == "text") | .text) | join("\n") end;

(split("\n") | map(fromjson? // empty)) as $events
| {
    time: $time,
    trigger: $trigger,
    session_id: $session_id,
    cwd: $cwd,
    mark_written: $mark_written,
    turn: $turn,
    state: $state,
    uncommitted: ($uncommitted | split("\n") | map(select(. != ""))),
    held_worktrees: $held_worktrees,
    last_prompt: ([$events[] | select(.type == "user") | text_of | select(. != "")] | last // "" | .[:300]),
    last_reply_tail: ([$events[] | select(.type == "assistant") | text_of | select(. != "")] | last // "" | .[-600:])
}
JQ
    )

    # Stream the transcript through stdin, since its tail outgrows an argument.
    mkdir --parents -- "$(dirname -- "${close_log}")"
    print_transcript_tail "${transcript_path}" |
        command jq \
            --raw-input \
            --slurp \
            --compact-output \
            --arg "time" "$(date '+%Y-%m-%dT%H:%M:%S')" \
            --arg "trigger" "${trigger}" \
            --arg "session_id" "${session_id}" \
            --arg "cwd" "${cwd}" \
            --arg "mark_written" "${mark_written}" \
            --arg "turn" "${turn}" \
            --arg "state" "${state}" \
            --arg "uncommitted" "${uncommitted}" \
            --argjson "held_worktrees" "${held_worktrees}" \
            "${filter}" \
            >>"${close_log}"
}

# Print a JSON array with one entry per worktree the session still holds: its
# path, its commits not yet on the main checkout's branch and its uncommitted
# paths. Record the other-repo worktree a close in this repo's cwd can't see.
describe_held_worktrees() {
    local transcript_path="$1"
    local entries="[]"
    local path
    local main_checkout
    local main_branch
    local ahead
    local uncommitted

    while IFS= read -r -d '' path; do
        main_checkout="$(git -C "${path}" rev-parse --path-format="absolute" --git-common-dir)/.."
        main_branch=$(git -C "${main_checkout}" branch --show-current)
        ahead=$(git -C "${path}" rev-list --count "${main_branch}..HEAD")
        uncommitted=$(git -C "${path}" status --porcelain)
        entries=$(
            command jq \
                --compact-output \
                --arg "path" "${path}" \
                --argjson "ahead" "${ahead:-null}" \
                --arg "uncommitted" "${uncommitted}" \
                '. + [{path: $path, ahead: $ahead, uncommitted: ($uncommitted | split("\n") | map(select(. != "")))}]' \
                <<<"${entries}"
        )
    done < <(print_held_worktrees "${transcript_path}")

    echo "${entries}"
}

# Print the transcript's last lines, or nothing when it's gone.
print_transcript_tail() {
    local transcript_path="$1"

    if [[ -f "${transcript_path}" ]]; then
        tail --lines "${close_log_transcript_lines}" -- "${transcript_path}"
    fi
}

# Leave the full-screen Space now rather than once the window closes, since the
# page is done; claude_run skips its own follow after a requested close. Pass
# the session id so the hop skips once focus has moved on to another window.
# Pass the claude pid when already known, so the hop skips its own ancestor walk.
leave_full_screen_space() {
    local session_id="$1"
    local claude_pid="$2"

    if ! "${HOME}/.dot-star/ai/claude/follow_closed_full_screen_space.sh" "now" "${session_id}" "${claude_pid}"; then
        # Close the session anyway; the script already printed why the hop failed.
        true
    fi
}
