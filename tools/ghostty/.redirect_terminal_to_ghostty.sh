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

# Read Terminal's front window full-screen state through System Events, which needs Accessibility permission for Terminal.
terminal_is_full_screen() {
    local full_screen
    full_screen="$(osascript -e 'tell application "System Events" to get value of attribute "AXFullScreen" of front window of process "Terminal"' 2>/dev/null)"
    [[ "${full_screen}" == "true" ]]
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

# Close this shell's Terminal window after the shell exits, quitting Terminal when it was the only window.
# Wait for the exit, so Terminal has no running process to warn about.
close_terminal_after_exit() {
    local this_tty
    this_tty="$(tty)"
    nohup osascript - "${this_tty}" >/dev/null 2>&1 <<'EOF' &
on run argv
    delay 0.5
    set thisTty to item 1 of argv
    tell application "Terminal"
        if (count of windows) is 1 then
            quit
        else
            close (every window whose tty of selected tab is thisTty)
        end if
    end tell
end run
EOF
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
            return
        fi
        seconds_left=$((seconds_left - 1))
    done
    printf '\n'

    if terminal_is_full_screen; then
        open_ghostty_window "true"
    else
        open_ghostty_window "false"
    fi
    close_terminal_after_exit
    exit
}

redirect_terminal_to_ghostty
