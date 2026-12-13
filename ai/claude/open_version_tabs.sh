#!/usr/bin/env bash

# Open a Ghostty tab in the calling session's window for each candidate-version
# mini repo, so each one is a tab away from its `d`, then hand focus back to the
# session's own tab.
#
# Usage:
#   open_version_tabs.sh <version_dir> [<version_dir> ...]
#
# Exits 1 outside Ghostty, whose scripting is what opens a tab, so the caller
# can fall back to handing over a `cd`.
#
# Logs every run to:
#   ~/.cache/claude-state-hook/open_version_tabs.log

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../files/Users/user/.claude/hooks/claude_state_dir.inc.sh"
log_file="${claude_state_dir}/open_version_tabs.log"

# Append a timestamped line, so a tab landing in the wrong window can be traced.
log() {
    local message="$1"

    mkdir -p "$(dirname "${log_file}")"
    echo "$(date "+%Y-%m-%d %H:%M:%S") ${message}" >>"${log_file}"
}

# Print the /dev path of the nearest ancestor's terminal. Claude runs this
# script under a shell with no tty, so the tty is read off the claude process.
session_tty() {
    local process_id="$$"
    local parent_id
    local tty_name

    while [[ "${process_id}" -gt 1 ]]; do
        tty_name="$(ps -o tty= -p "${process_id}" | tr -d ' ')"
        if [[ -n "${tty_name}" && "${tty_name}" != "?"* ]]; then
            if [[ "${tty_name}" != "tty"* ]]; then
                tty_name="tty${tty_name}"
            fi
            echo "/dev/${tty_name}"
            return 0
        fi

        parent_id="$(ps -o ppid= -p "${process_id}" | tr -d ' ')"
        process_id="${parent_id}"
    done

    return 1
}

if [[ "${#}" -eq 0 ]]; then
    echo "usage: open_version_tabs.sh <version_dir> [<version_dir> ...]" >&2
    exit 2
fi

if [[ "${TERM_PROGRAM:-}" != "ghostty" ]]; then
    log "skip: TERM_PROGRAM is \"${TERM_PROGRAM:-}\", not ghostty"
    echo "open_version_tabs.sh: not in Ghostty; open the version dirs by hand." >&2
    exit 1
fi

for version_dir in "${@}"; do
    if [[ ! -d "${version_dir}" ]]; then
        log "fail: no such directory \"${version_dir}\""
        echo "open_version_tabs.sh: no such directory \"${version_dir}\"" >&2
        exit 1
    fi
done

# Target the window holding this session's tty, never the front window: focus
# may sit on another Ghostty window when the script runs.
if ! tty_path="$(session_tty)"; then
    log "fail: no ancestor of process ${$} has a terminal"
    echo "open_version_tabs.sh: no terminal found for this session; open the version dirs by hand." >&2
    exit 1
fi

# Open the tabs beside the terminal holding the tty, walking every split. Print
# the matched window's id (empty when none matched), then the front window's.
find_window_script="$(
    cat <<'APPLESCRIPT'
on run argv
    set wanted_tty to item 1 of argv
    set version_dirs to rest of argv
    tell application "Ghostty"
        set front_window_id to ""
        try
            set front_window_id to id of front window
        end try
        repeat with candidate_window in windows
            repeat with candidate_tab in tabs of candidate_window
                repeat with candidate_terminal in terminals of candidate_tab
                    if tty of candidate_terminal is wanted_tty then
                        set session_window to contents of candidate_window
                        set session_tab to contents of candidate_tab
                        repeat with version_dir in version_dirs
                            set surface_config to new surface configuration
                            set initial working directory of surface_config to (version_dir as text)
                            new tab in session_window with configuration surface_config
                        end repeat
                        select tab session_tab
                        return (id of session_window) & linefeed & front_window_id
                    end if
                end repeat
            end repeat
        end repeat
    end tell
    return "" & linefeed & front_window_id
end run
APPLESCRIPT
)"

if ! window_ids="$(osascript - "${tty_path}" "${@}" <<<"${find_window_script}" 2>&1)"; then
    log "fail: osascript for ${tty_path}: ${window_ids}"
    echo "open_version_tabs.sh: Ghostty scripting failed: ${window_ids}" >&2
    exit 1
fi

{
    IFS= read -r session_window_id
    IFS= read -r front_window_id
} <<<"${window_ids}"

if [[ -z "${session_window_id}" ]]; then
    log "fail: no Ghostty window holds ${tty_path} (front window ${front_window_id})"
    echo "open_version_tabs.sh: no Ghostty window holds \"${tty_path}\"; open the version dirs by hand." >&2
    exit 1
fi

log "open: tty ${tty_path}, session window ${session_window_id}, front window ${front_window_id}, dirs ${*}"
