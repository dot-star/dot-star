# Read a process's terminal name, the short handle a person can say for the
# session running there. Source this; don't execute it.

# Print the terminal a process runs on (e.g. ttys003), or nothing when the
# process is gone or has no terminal.
print_process_tty() {
    local process_id="$1"
    local tty_name

    if ! tty_name="$(ps -o tty= -p "${process_id}")"; then
        return 0
    elif [[ "${tty_name}" == "?"* ]]; then
        return 0
    fi

    # Strip the padding ps adds to fill the column.
    printf '%s' "${tty_name// /}"
}
