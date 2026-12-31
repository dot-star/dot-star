#!/usr/bin/env bash

# Minimize the terminal window a finished claude session ran in, so the
# cleanup that follows runs out of the way until the shell exits and closes it.
#
# Acts on the focused window, since the user just typed /exit there, and only
# when that window belongs to the terminal app this shell runs in. A window
# holding other tabs gets this tab moved into a window of its own first, so the
# minimize leaves the sibling tabs on screen.
#
# Usage:
#   minimize_own_window.sh [<session_id>]
#
# Skips a full-screen window, which macOS won't minimize; the close hook's hop
# off the Space covers that case. Pass the closing claude session's id to also
# skip once focus has left the window that session recorded at SessionStart, so
# a close that already moved you on never minimizes the window you moved to.
#
# Skips silently where minimizing can't apply (Hammerspoon not installed or not
# running, no terminal app to match). Fails loudly when Hammerspoon is running
# but its client can't reach it, since that is a missing `hs.ipc` or a line of
# init.lua ahead of `hs.ipc` that errored on load.
#
# Logs each run's inputs and outcome to minimize_own_window.log in the claude
# state folder, so a minimize that hit the wrong window can be traced.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../files/Users/user/.claude/hooks/claude_state_dir.inc.sh"

log() {
    mkdir -p -- "${claude_state_dir}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') [pid $$] $1" >>"${claude_state_dir}/minimize_own_window.log"
}

hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

if [[ "${OSTYPE}" != "darwin"* || ! -x "${hammerspoon_cli}" ]]; then
    exit 0
elif ! pgrep -x "Hammerspoon" >/dev/null; then
    # Skip quietly, since quitting Hammerspoon is a choice rather than a fault.
    log "skipped: Hammerspoon isn't running"
    exit 0
fi

# Read the terminal's bundle id off the variable macOS hands every process an
# app launches, so a window of some other app is never touched.
terminal_bundle_id="${__CFBundleIdentifier:-}"

if [[ -z "${terminal_bundle_id}" ]]; then
    log "skipped: no __CFBundleIdentifier to name the terminal app"
    exit 0
fi

session_id="${1:-}"

# Pick the session's window record, falling back to the copy SessionEnd sets
# aside, since this runs after claude exits.
window_record="${claude_state_dir}/${session_id}.window"
if [[ ! -f "${window_record}" ]]; then
    window_record="${claude_state_dir}/${session_id}.closed_window"
fi

# Read the closing session's window id off the record announce_window_state.py
# writes at SessionStart (`<window id> <bundle id>`); pass Lua `nil` when there's
# none, so the focused window counts as the closing one.
closing_window_id="nil"
if [[ -z "${session_id}" ]]; then
    log "no session id passed; the focused window counts as the closing one"
elif [[ ! -f "${window_record}" ]]; then
    log "no window recorded for session ${session_id}; the focused window counts as the closing one"
else
    read -r recorded_window_id _ <"${window_record}" || true
    if [[ "${recorded_window_id:-}" =~ ^[0-9]+$ ]]; then
        closing_window_id="${recorded_window_id}"
        log "read window ${closing_window_id} from ${window_record##*/}"
    else
        log "no window id in the record for session ${session_id}; the focused window counts as the closing one"
    fi
fi

# Return a one-line outcome naming each window the script looked at, for the log.
# Run quiet: Hammerspoon clones its console to non-quiet clients, flooding "already recursing" warnings.
if ! outcome="$(
    "${hammerspoon_cli}" \
        -q \
        -c "
local function describe(window)
    if window == nil then
        return 'no window'
    end
    return string.format('window %s %q (%s, %d tabs)', tostring(window:id()), window:title() or '', window:application():bundleID() or '', window:tabCount() or 0)
end
local window = hs.window.focusedWindow()
local closing_window_id = ${closing_window_id}
if window == nil then
    return 'skipped: no focused window'
elseif window:application():bundleID() ~= '${terminal_bundle_id}' then
    return 'skipped: focused ' .. describe(window) .. ' belongs to another app'
elseif closing_window_id ~= nil and window:id() ~= closing_window_id then
    return 'skipped: focused ' .. describe(window) .. ' is not the closing window ' .. closing_window_id
elseif window:isFullScreen() then
    return 'skipped: focused ' .. describe(window) .. ' is full screen'
end
local moved = ''
if (window:tabCount() or 0) > 1 then
    local original_id = window:id()
    moved = 'moved tab out of ' .. describe(window) .. '; '
    window:application():selectMenuItem({'Window', 'Move Tab to New Window'})

    -- Wait for the new window to take focus, so the minimize never lands on the window keeping the sibling tabs.
    for _ = 1, 20 do
        window = hs.window.focusedWindow()
        if window ~= nil and window:id() ~= original_id then
            break
        end
        hs.timer.usleep(50000)
    end
    if window ~= nil and window:id() == original_id then
        return moved .. 'skipped: focus stayed on ' .. describe(window) .. ', which keeps the other tabs'
    end
end
if window == nil then
    return moved .. 'skipped: no focused window after the move'
end
window:minimize()
return moved .. 'minimized ' .. describe(window)
"
)"; then
    log "failed: Hammerspoon couldn't run the minimize"
    echo "Couldn't minimize through Hammerspoon. Check ~/.hammerspoon/init.lua has require('hs.ipc') (./install.sh adds it), then reload its config." >&2
    echo "If it does, a line of init.lua ahead of require('hs.ipc') may have errored on load; the Hammerspoon console (its menu bar icon > Console) shows the error." >&2
    exit 1
fi

log "${outcome}"
