# Print the `bat' command name, or nothing when neither build is installed.
find_bat_command() {
    # Prefer `bat', falling back to Debian's renamed `batcat' binary.
    if command -v "bat" &>/dev/null; then
        echo "bat"
    elif command -v "batcat" &>/dev/null; then
        echo "batcat"
    fi
}

# Wrap `cat' with `bat' for syntax-highlighted interactive output.
pretty_cat() {
    local bat_cmd

    bat_cmd="$(find_bat_command)"

    # Pretty-print interactively; pass through plain cat for pipes and scripts.
    if [[ -t 1 ]] && [[ -n "${bat_cmd}" ]]; then
        "${bat_cmd}" --style=plain "${@}"
    else
        command cat "${@}"
    fi
}
alias cat="pretty_cat"
