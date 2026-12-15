# Redirect a shell opened in macOS Terminal to a fresh Ghostty window, after a countdown any key cancels.

# Give enough time to read the line and press a key on a Terminal window that was meant.
REDIRECT_TERMINAL_COUNTDOWN_SECONDS=3

# Wait for one keypress, without echoing it, for up to a second; succeed only when a key came.
read_key_within_second() {
    if [[ -n "${BASH_VERSION}" ]]; then
        read -t 1 -n 1 -s -r
    elif [[ -n "${ZSH_VERSION}" ]]; then
        read -t 1 -k 1 -s
    fi
}

# Append a timestamped line to the redirect log, so a redirect that picked the wrong window can be traced.
redirect_terminal_log() {
    local log_file="${XDG_STATE_HOME:-${HOME}/.local/state}/dot-star/redirect_terminal_to_ghostty.log"

    mkdir -p "${log_file%/*}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') [pid $$] $1" >>"${log_file}"
}

# Read the full-screen state of the window holding this shell's tty, never the front window, matched to its System Events window by frame.
# Grant Terminal Accessibility permission, which System Events needs for the read.
terminal_is_full_screen() {
    local this_tty
    local full_screen

    this_tty="$(tty)"
    full_screen="$(
        osascript - "${this_tty}" 2>&1 <<'EOF'
on run argv
    set thisTty to item 1 of argv
    set windowBounds to missing value
    tell application "Terminal"
        repeat with candidateWindow in windows
            if (tty of tabs of candidateWindow) contains thisTty then
                set windowBounds to bounds of candidateWindow
                exit repeat
            end if
        end repeat
    end tell
    if windowBounds is missing value then
        return "no Terminal window holds " & thisTty
    end if

    set {windowLeft, windowTop, windowRight, windowBottom} to windowBounds
    tell application "System Events" to tell process "Terminal"
        repeat with candidateWindow in windows
            set {candidateX, candidateY} to value of attribute "AXPosition" of candidateWindow
            set {candidateWidth, candidateHeight} to value of attribute "AXSize" of candidateWindow
            if candidateX = windowLeft and candidateY = windowTop and candidateWidth = (windowRight - windowLeft) and candidateHeight = (windowBottom - windowTop) then
                return ((value of attribute "AXFullScreen" of candidateWindow) as string) & " for the window at " & candidateX & "," & candidateY
            end if
        end repeat
    end tell
    return "no System Events window at bounds " & windowLeft & "," & windowTop & "," & windowRight & "," & windowBottom
end run
EOF
    )"
    redirect_terminal_log "full-screen check for ${this_tty}: ${full_screen}"
    [[ "${full_screen}" == "true for "* ]]
}

# Open a Ghostty window, launching Ghostty when it isn't running, and take it full screen when asked.
open_ghostty_window() {
    local full_screen="${1}"
    osascript - "${full_screen}" >/dev/null <<'EOF'
on run argv
    set wantFullScreen to (item 1 of argv) is "true"
    tell application "Ghostty"
        if it is running then
            set targetWindow to new window
        else
            -- Let a cold launch open its own first window rather than adding a second.
            activate
            repeat 50 times
                if (count of windows) > 0 then
                    exit repeat
                end if
                delay 0.1
            end repeat
            set targetWindow to front window
        end if
        activate
        if wantFullScreen then
            perform action "toggle_fullscreen" on focused terminal of targetWindow
        end if
    end tell
end run
EOF
}

# Close this shell's Terminal window once the shell exits, unless other tabs share it, then quit Terminal when no window is left.
# Match any tab, not the selected one: the shell's tab needn't be selected.
close_terminal_after_exit() {
    local this_tty

    this_tty="$(tty)"
    (
        trap '' HUP
        outcome="$(
            osascript - "${this_tty}" 2>&1 <<'EOF'
-- Read a window's tab ttys, or an empty list for a window that holds no tabs, such as one still closing, whose read errors.
on tabTtysOf(candidateWindow)
    try
        tell application "Terminal" to return tty of tabs of candidateWindow
    on error
        return {}
    end try
end tabTtysOf

-- Count only windows that still hold a tab, so a window caught mid-close never keeps Terminal running.
on countWindowsWithTabs()
    set windowsWithTabs to 0
    tell application "Terminal" to set candidateWindows to windows
    repeat with candidateWindow in candidateWindows
        if my tabTtysOf(candidateWindow) is not {} then
            set windowsWithTabs to windowsWithTabs + 1
        end if
    end repeat
    return windowsWithTabs
end countWindowsWithTabs

on run argv
    -- Wait for the exit, so Terminal has no running process to warn about.
    delay 0.5
    set thisTty to item 1 of argv
    set outcome to "window already closed"
    tell application "Terminal"
        repeat with candidateWindow in windows
            if my tabTtysOf(candidateWindow) contains thisTty then
                if (count of tabs of candidateWindow) is 1 then
                    close candidateWindow
                    set outcome to "closed its window"
                else
                    set outcome to "kept its window, which holds other tabs"
                end if
                exit repeat
            end if
        end repeat
    end tell
    set windowsWithTabs to countWindowsWithTabs()
    if windowsWithTabs is 0 then
        tell application "Terminal" to quit
        set outcome to outcome & "; quit Terminal with no window left"
    else
        set outcome to outcome & "; left Terminal running with window count " & windowsWithTabs
    end if
    return outcome
end run
EOF
        )"
        redirect_terminal_log "close step for ${this_tty}: ${outcome}"
    ) </dev/null >/dev/null 2>&1 &
    disown
}

# Find Ghostty by its bundle id through Spotlight, wherever it's installed.
ghostty_is_installed() {
    local ghostty_path
    ghostty_path="$(mdfind "kMDItemCFBundleIdentifier == 'com.mitchellh.ghostty'" 2>/dev/null)"
    [[ -n "${ghostty_path}" ]]
}

redirect_terminal_to_ghostty() {
    local seconds_left

    if [[ "${OSTYPE}" != "darwin"* ]]; then
        return
    elif [[ "${TERM_PROGRAM}" != "Apple_Terminal" ]]; then
        return
    elif [[ ! -t 0 ]]; then
        return
    elif ! ghostty_is_installed; then
        return
    fi

    seconds_left="${REDIRECT_TERMINAL_COUNTDOWN_SECONDS}"
    while ((seconds_left > 0)); do
        printf '\rSwitching to Ghostty in %s... Press any key to stay in Terminal. ' "${seconds_left}"
        if read_key_within_second; then
            printf '\nStaying in Terminal.\n'
            redirect_terminal_log "stayed in Terminal on a keypress in $(tty)"
            return
        fi
        seconds_left=$((seconds_left - 1))
    done
    printf '\n'

    if terminal_is_full_screen; then
        redirect_terminal_log "opening a full-screen Ghostty window for $(tty)"
        open_ghostty_window "true"
    else
        redirect_terminal_log "opening a Ghostty window for $(tty)"
        open_ghostty_window "false"
    fi
    close_terminal_after_exit
    exit
}

redirect_terminal_to_ghostty
