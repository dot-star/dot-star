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
# Skips silently where minimizing can't apply (no Hammerspoon installed, no
# terminal app to match). Fails loudly when Hammerspoon is installed but its
# client can't reach it, since that is a missing `hs.ipc`, a stopped app or a
# line of init.lua ahead of `hs.ipc` that errored on load.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../files/Users/user/.claude/hooks/claude_state_dir.inc.sh"

hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

if [[ "${OSTYPE}" != "darwin"* || ! -x "${hammerspoon_cli}" ]]; then
    exit 0
fi

# Read the terminal's bundle id off the variable macOS hands every process an
# app launches, so a window of some other app is never touched.
terminal_bundle_id="${__CFBundleIdentifier:-}"

if [[ -z "${terminal_bundle_id}" ]]; then
    exit 0
fi

# Read the closing session's window id off the record announce_window_state.py
# writes at SessionStart (`<window id> <bundle id>`); pass Lua `nil` when there's
# none, so the focused window counts as the closing one.
session_id="${1:-}"
closing_window_id="nil"
window_record="${claude_state_dir}/${session_id}.window"
if [[ -n "${session_id}" && -f "${window_record}" ]]; then
    read -r recorded_window_id _ <"${window_record}" || true
    if [[ "${recorded_window_id:-}" =~ ^[0-9]+$ ]]; then
        closing_window_id="${recorded_window_id}"
    fi
fi

# Run quiet: Hammerspoon clones its console to non-quiet clients, flooding "already recursing" warnings.
if ! "${hammerspoon_cli}" \
    -q \
    -c "
local window = hs.window.focusedWindow()
local closing_window_id = ${closing_window_id}
if window == nil or window:application():bundleID() ~= '${terminal_bundle_id}' then
    return
end
if closing_window_id ~= nil and window:id() ~= closing_window_id then
    return
end
if window:isFullScreen() then
    return
end
if (window:tabCount() or 0) > 1 then
    window:application():selectMenuItem({'Window', 'Move Tab to New Window'})
    window = hs.window.focusedWindow()
end
if window ~= nil then
    window:minimize()
end
" >/dev/null; then
    echo "Couldn't minimize through Hammerspoon. Check it's running with require('hs.ipc') in ~/.hammerspoon/init.lua (./install.sh adds it), then reload its config." >&2
    echo "If it is, a line of init.lua ahead of require('hs.ipc') may have errored on load; the Hammerspoon console (its menu bar icon > Console) shows the error." >&2
    exit 1
fi
