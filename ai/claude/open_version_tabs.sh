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

set -euo pipefail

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
    echo "open_version_tabs.sh: not in Ghostty; open the version dirs by hand." >&2
    exit 1
fi

for version_dir in "${@}"; do
    if [[ ! -d "${version_dir}" ]]; then
        echo "open_version_tabs.sh: no such directory \"${version_dir}\"" >&2
        exit 1
    fi
done

# Target the window holding this session's tty, never the front window: focus
# may sit on another Ghostty window when the script runs.
if ! tty_path="$(session_tty)"; then
    echo "open_version_tabs.sh: no terminal found for this session; open the version dirs by hand." >&2
    exit 1
fi

# Open the tabs beside the terminal holding the tty, walking every split.
find_window_script="$(
    cat <<'APPLESCRIPT'
on run argv
    set wanted_tty to item 1 of argv
    set version_dirs to rest of argv
    tell application "Ghostty"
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
                        return
                    end if
                end repeat
            end repeat
        end repeat
    end tell
    error "no Ghostty terminal holds " & wanted_tty
end run
APPLESCRIPT
)"

if ! osascript - "${tty_path}" "${@}" <<<"${find_window_script}" >/dev/null; then
    echo "open_version_tabs.sh: no Ghostty window holds \"${tty_path}\"; open the version dirs by hand." >&2
    exit 1
fi
