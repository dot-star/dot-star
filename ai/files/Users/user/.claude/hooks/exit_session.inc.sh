# Helpers for the hooks that close a claude session once it's marked for prune:
# find the session's claude process, leave its full-screen Space and tell
# claude_run (ai/.aliases.sh) the coming SIGTERM was asked for. Source this;
# don't execute it.

prune_marks_dir="/tmp/claude/prune_marks"

# Hold this word in a prune mark to close even over commits a close would
# strand: `xx` promises to touch nothing in git, so it takes the close as asked.
forced_close_word="force"

# Hold one file per session a mid-turn `z` asked to close at turn end without
# pruning; the close Stop hook deletes it as it closes the session.
close_marks_dir="/tmp/claude/close_marks"

# Hold one file per session whose turn is still running, so a bare `x` sent
# mid-turn waits for that turn's work instead of killing it.
open_turns_dir="/tmp/claude/open_turns"

# Read the session's state word (busy, decision, ready) from announce_window_state.py.
source "$(dirname -- "${BASH_SOURCE[0]}")/claude_state_dir.inc.sh"

# Keep the close log outside the transcript, since prune.sh deletes that.
close_log="${HOME}/.claude/session_close.jsonl"

# Rotate past this size into a single .1 file, so the log never grows unbounded.
close_log_max_bytes=$((1024 * 1024))

# Read only the transcript's tail, since a long session runs to megabytes.
close_log_transcript_lines=400

# Print the nearest `claude` ancestor's pid, or nothing.
# Walk up from the parent, since a hook may run under a `sh -c` wrapper.
# Return nonzero on a failed lookup: a command substitution drops `set -e`.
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

# Succeed when the session's prune mark asks to close whatever it strands.
is_forced_close() {
    local session_id="$1"
    local mark="${prune_marks_dir}/${session_id}"
    local content

    if [[ ! -f "${mark}" ]]; then
        return 1
    fi

    content=$(<"${mark}")
    [[ "${content}" == "${forced_close_word}" ]]
}

# Print the main checkout of each repo the session worked in, NUL-terminated
# and deduplicated: the cwd's, plus the one behind every worktree the
# transcript touched, since a land tears its worktree down but not its repo.
print_session_repos() {
    local cwd="$1"
    local transcript_path="$2"
    local path
    local common_dir

    while IFS= read -r -d '' path; do
        if common_dir=$(git -C "${path}" rev-parse --path-format="absolute" --git-common-dir 2>/dev/null); then
            printf '%s\0' "$(dirname -- "${common_dir}")"
        fi
    done < <(
        printf '%s\0' "${cwd}"
        while IFS= read -r -d '' path; do
            printf '%s\0' "${path%/.claude/worktrees/*}"
        done < <(print_touched_worktrees "${transcript_path}")
    ) |
        sort --zero-terminated --unique
}

# Succeed when GitHub requires a pull request to change <branch> on <remote>,
# through branch protection or a ruleset. Fail on any other host or a failed
# lookup, so an offline close still goes through.
requires_pull_request() {
    local repo="$1"
    local remote="$2"
    local branch="$3"
    local url
    local url_path
    local owner_path
    local slug
    local ruleset_requires
    local protection_requires

    if ! url=$(git -C "${repo}" remote get-url "${remote}" 2>/dev/null); then
        return 1
    elif [[ "${url}" != *"github.com"* ]]; then
        return 1
    fi

    # Keep the owner and name, the last two segments of an ssh or https URL.
    url_path="${url%.git}"
    owner_path="${url_path%/*}"
    slug="${owner_path##*[:/]}/${url_path##*/}"

    ruleset_requires=$(
        gh api \
            "repos/${slug}/rules/branches/${branch}" \
            --jq 'any(.[]; .type == "pull_request")' \
            2>/dev/null
    ) || true
    if [[ "${ruleset_requires}" == "true" ]]; then
        return 0
    fi

    # Read classic protection too, which answers only an admin and 404s for everyone else.
    protection_requires=$(
        gh api \
            "repos/${slug}/branches/${branch}/protection" \
            --jq '.required_pull_request_reviews != null' \
            2>/dev/null
    ) || true
    [[ "${protection_requires}" == "true" ]]
}

# Print "<repo>: <branch> is N ahead of <upstream>" when <repo>'s checked-out
# branch holds commits no remote branch carries and GitHub only takes them
# through a pull request, so a close would strand them. Print nothing otherwise.
describe_unshipped_commits() {
    local repo="$1"
    local branch
    local upstream
    local ahead
    local remote_branches

    branch=$(git -C "${repo}" branch --show-current 2>/dev/null) || true
    if [[ -z "${branch}" ]]; then
        return 0
    fi

    # Skip a branch with no upstream, a local-only line nobody ships.
    if ! upstream=$(git -C "${repo}" rev-parse --abbrev-ref "${branch}@{upstream}" 2>/dev/null); then
        return 0
    fi

    ahead=$(git -C "${repo}" rev-list --count "${upstream}..${branch}")
    if [[ "${ahead}" -eq 0 ]]; then
        return 0
    fi

    # Count the commits shipped once any remote branch carries them, a pushed PR branch included.
    remote_branches=$(
        git -C "${repo}" for-each-ref \
            --contains "${branch}" \
            --format="%(refname)" \
            "refs/remotes"
    )
    if [[ -n "${remote_branches}" ]]; then
        return 0
    fi

    if ! requires_pull_request "${repo}" "${upstream%%/*}" "${upstream#*/}"; then
        return 0
    fi

    echo "${repo}: ${branch} is ${ahead} ahead of ${upstream}"
}

# Print one line per repo the session worked in whose commits a close would
# strand, per describe_unshipped_commits, or nothing when every one shipped.
describe_session_unshipped_commits() {
    local cwd="$1"
    local transcript_path="$2"
    local repo

    while IFS= read -r -d '' repo; do
        describe_unshipped_commits "${repo}"
    done < <(print_session_repos "${cwd}" "${transcript_path}")
}

# Print the session's turn: "open" while running, "blocked" once a Stop hook
# sent Claude back, "closed" once ended, "none" before any prompt.
# Compare at prompt time, once every parallel Stop hook has written.
describe_turn() {
    local session_id="$1"
    local turn_file="${open_turns_dir}/${session_id}"
    local blocked_file="${claude_state_dir}/${session_id}.stop_blocked"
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
# uncommitted paths, held worktrees and the last exchange, so a close that
# came too early (dirty tree, reply still waiting) shows.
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
    if [[ -f "${claude_state_dir}/${session_id}.state" ]]; then
        state=$(<"${claude_state_dir}/${session_id}.state")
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

# Print a JSON array of the worktrees the session still holds: path, commits
# not on the main checkout's branch and uncommitted paths. Record the
# other-repo worktree a close in this repo's cwd can't see.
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

# Succeed when the last reply offered <token> as a bracket option, e.g. `z` for
# a **`[z]ip`** row or its **`[z1]`** variants. Require the bold, so prose naming
# an option isn't an offer.
is_offered_option() {
    local token="$1"
    local transcript_path="$2"

    # Read a fork's parent first, whose last reply stands until the fork has its own.
    # Join every message of the last turn, since a correction can follow the menu.
    {
        print_transcript_tail "${CLAUDE_FORKED_TRANSCRIPT:-}"
        print_transcript_tail "${transcript_path}"
    } |
        command jq \
            --raw-input \
            --slurp \
            --exit-status \
            --arg "offer" "\\*\\*\`\\[${token}[0-9]*\\]" \
            'def text_of: .message.content
                | if type == "string" then . else map(select(.type == "text") | .text) | join("\n") end;
            reduce (
                split("\n")[]
                | fromjson?
                | select(.type == "user" or .type == "assistant")
                | select((.isMeta or .isSidechain) | not)
                | {type, text: text_of}
                | select(.text != "")
            ) as $message (
                {reply: "", answered: false};
                if $message.type == "user" then
                    .answered = true
                elif .answered then
                    {reply: $message.text, answered: false}
                else
                    .reply += "\n" + $message.text
                end
            )
            | .reply
            | test($offer; "i")' \
            >/dev/null
}

# Leave the full-screen Space now, not once the window closes; claude_run
# skips its follow after a requested close. Pass the session id and
# pid so the hop can skip itself or its ancestor walk.
leave_full_screen_space() {
    local session_id="$1"
    local claude_pid="$2"

    if ! "${HOME}/.dot-star/ai/claude/follow_closed_full_screen_space.sh" "now" "${session_id}" "${claude_pid}"; then
        # Close the session anyway; the script already printed why the hop failed.
        true
    fi
}
