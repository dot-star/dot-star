# Open a Ghostty or Terminal.app window running a clean `claude_run` forked from another
# session. Source this; don't execute it. The window gets the parent's session
# id, transcript path and SendMessage address in its environment, where
# announce_fork_parent.sh picks them up at SessionStart.
#
# The window opens in the main checkout, even from a worktree, so the fork never
# shares the parent's worktree; it makes its own. A window rather than a tab
# keeps the fork's separate objective out of the parent's tab bar.

source "$(dirname -- "${BASH_SOURCE[0]}")/claude_session_dir.inc.sh"

# Read the window announce_window_state.py records per session at SessionStart
# (`<window id> <bundle id>`), from its STATE_DIR in terminal_tty.py.
session_window_records_dir="/tmp/claude-state-hook"

# Echo the SendMessage address of the `claude` process running this hook; return 1 when none is found.
# Each session listens on /tmp/cc-socks/<its claude pid>.sock, and SendMessage takes that path as `uds:<path>`.
claude_session_address() {
    local pid="${PPID}"
    local command_name
    local socket

    while [ -n "${pid}" ] && [ "${pid}" -gt 1 ]; do
        command_name=$(ps -o comm= -p "${pid}")
        if [ "${command_name##*/}" != "claude" ]; then
            pid=$(ps -o ppid= -p "${pid}" | tr -d ' ')
            continue
        fi

        socket="/tmp/cc-socks/${pid}.sock"
        if [ ! -S "${socket}" ]; then
            return 1
        fi
        printf '%s' "uds:${socket}"
        return 0
    done
    return 1
}

# Echo the argument single-quoted for the shell, every byte passed through as is.
# Replaces `printf '%q'`, whose macOS bash 3.2 build splits a multibyte character (`⌥`) into invalid UTF-8.
shell_quote() {
    local quote="'"
    local escaped_quote="'\\''"

    printf '%s' "'${1//${quote}/${escaped_quote}}'"
}

# Save the task to a unique file in the directory and echo the file's path.
save_fork_task() {
    local task_dir="${1}"
    local task="${2}"
    local task_file

    if ! task_file=$(mktemp "${task_dir}/fork_task.XXXXXX"); then
        return 1
    fi
    printf '%s' "${task}" >"${task_file}"
    printf '%s' "${task_file}"
}

# Echo the shell argument that reads the saved task file back.
# Keeps the task's non-ASCII text off the typed command line, since Ghostty's `initial input` re-encodes each UTF-8 byte as its own character.
fork_task_argument() {
    local task_file="${1}"

    printf '%s' "\"\$(cat $(shell_quote "${task_file}"))\""
}

# Echo the terminal app to open the fork window in, as TERM_PROGRAM names it; echo nothing when it's unknown.
fork_terminal_app() {
    if [ -n "${TERM_PROGRAM:-}" ]; then
        printf '%s' "${TERM_PROGRAM}"

    # Fall back to Ghostty's own variable, which still reaches a background session the Claude Code daemon starts without TERM_PROGRAM.
    elif [ -n "${GHOSTTY_RESOURCES_DIR:-}" ]; then
        printf '%s' "ghostty"
    fi
}

# Echo the id of the window the session recorded at SessionStart; return 1 when none is on file.
session_window_id() {
    local records_dir="${1}"
    local session_id="${2}"
    local record_file="${records_dir}/${session_id}.window"
    local window_id

    if [ ! -f "${record_file}" ]; then
        return 1
    fi

    read -r window_id _ <"${record_file}" || true
    if [[ ! "${window_id:-}" =~ ^[0-9]+$ ]]; then
        return 1
    fi
    printf '%s' "${window_id}"
}

# Ask Hammerspoon to put the next Ghostty window in full screen only when the parent session's window is.
# Skip quietly when Hammerspoon can't be reached, so the fork still opens.
arm_fork_window_full_screen() {
    local session_id="${1}"
    local hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"
    local parent_window_id
    local recorded_window_id

    if [ ! -x "${hammerspoon_cli}" ]; then
        return 0
    fi

    # Pass Lua `nil` when no window is on file, so Hammerspoon falls back to full screen.
    parent_window_id="nil"
    if recorded_window_id=$(session_window_id "${session_window_records_dir}" "${session_id}"); then
        parent_window_id="${recorded_window_id}"
    fi

    # Run quiet: Hammerspoon clones its console to non-quiet clients, flooding "already recursing" warnings.
    if ! "${hammerspoon_cli}" \
        -q \
        -c "matchNextGhosttyWindowFullScreen(${parent_window_id})" >/dev/null 2>&1; then
        return 0
    fi
}

# Open the fork window and echo the directory it opened in; echo the reason and return 1 when it can't.
# Usage:
#   open_fork_window <session-id> <transcript-path> <cwd> [<task>]
open_fork_window() {
    local session_id="${1}"
    local transcript_path="${2}"
    local cwd="${3}"
    local task="${4:-}"
    local start_dir
    local git_common_dir
    local command_line
    local parent_address
    local task_file
    local terminal_app
    local error

    # Resolve the main checkout through the shared git dir, which every worktree points at.
    start_dir="${cwd}"
    if git_common_dir=$(git -C "${cwd}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
        start_dir=$(dirname -- "${git_common_dir}")
    fi

    command_line="CLAUDE_FORKED_FROM=$(shell_quote "${session_id}")"
    command_line+=" CLAUDE_FORKED_TRANSCRIPT=$(shell_quote "${transcript_path}")"
    if parent_address=$(claude_session_address); then
        command_line+=" CLAUDE_FORKED_FROM_ADDRESS=$(shell_quote "${parent_address}")"
    fi
    if [ -n "${task}" ]; then
        if ! task_file=$(save_fork_task "$(claude_session_dir "${session_id}")" "${task}"); then
            printf '%s' "fork couldn't save the task to the session tmp dir."
            return 1
        fi

        # Point the fork's prompt hook at the task file, so the task's arrival as the fork's first prompt can't fork again.
        command_line+=" CLAUDE_FORK_TASK_FILE=$(shell_quote "${task_file}")"
    fi

    # Launch through `claude_run` rather than `claude`, so the window minimizes and
    # closes once the fork's session ends, the same as `cl`.
    command_line+=" claude_run"
    if [ -n "${task}" ]; then
        command_line+=" $(fork_task_argument "${task_file}")"
    fi

    terminal_app=$(fork_terminal_app)

    # Pass every string as an argument, so nothing in the task needs AppleScript escaping.
    if [ "${terminal_app}" = "ghostty" ]; then
        # Arm the full-screen move before the window opens, since Hammerspoon spots the new window against the ones open now.
        arm_fork_window_full_screen "${session_id}"
        if ! error=$(
            osascript - "${start_dir}" "${command_line}"$'\n' 2>&1 <<'APPLESCRIPT'
on run argv
    tell application "Ghostty"
        new window with configuration {initial working directory:item 1 of argv, initial input:item 2 of argv}
    end tell
end run
APPLESCRIPT
        ); then
            printf '%s' "fork couldn't open a Ghostty window: ${error}"
            return 1
        fi
    elif [ "${terminal_app}" = "Apple_Terminal" ]; then
        # Change directory in the command itself, since `do script` has no working-directory option.
        if ! error=$(
            osascript - "cd -- $(shell_quote "${start_dir}") && ${command_line}" 2>&1 <<'APPLESCRIPT'
on run argv
    tell application "Terminal"
        do script (item 1 of argv)
        activate
    end tell
end run
APPLESCRIPT
        ); then
            printf '%s' "fork couldn't open a Terminal.app window: ${error}"
            return 1
        fi
    else
        printf '%s' "fork opens its window through AppleScript, so it only works under Ghostty or Terminal.app (TERM_PROGRAM is '${TERM_PROGRAM:-unset}')."
        return 1
    fi

    printf '%s' "${start_dir}"
}
