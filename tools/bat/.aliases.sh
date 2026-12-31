# Print the `bat' command name, or nothing when neither build is installed.
find_bat_command() {
    # Prefer `bat', falling back to Debian's renamed `batcat' binary.
    if command -v "bat" &>/dev/null; then
        echo "bat"
    elif command -v "batcat" &>/dev/null; then
        echo "batcat"
    fi
}

# Find the style relative to this file, so a worktree loads its own copy (zsh names the sourced file in $0).
markdown_style_file="$(builtin cd "$(dirname "${BASH_SOURCE[0]:-${0}}")/../glow" >/dev/null && pwd)/style.json"

# Check that the arguments are one markdown file and `glow' is there to render it.
can_render_markdown() {
    if [[ "${#}" -ne 1 ]]; then
        return 1
    elif [[ "${1}" != *".md" ]]; then
        return 1
    elif [[ ! -f "${1}" ]]; then
        return 1
    fi

    command -v "glow" &>/dev/null
}

# Wrap `cat' with `glow' for rendered markdown and `bat' for syntax-highlighted interactive output.
pretty_cat() {
    # Usage:
    #   $ cat notes.md          (rendered)
    #   $ cat script.sh         (highlighted)
    #   $ cat -n notes.md       (highlighted source, numbered)
    #   $ command cat notes.md  (raw source)

    local bat_cmd
    local arg

    bat_cmd="$(find_bat_command)"

    for arg in "${@}"; do
        if [[ "${arg}" == "-n" ]]; then
            continue
        elif [[ "${arg}" == "-s" ]]; then
            continue
        elif [[ "${arg}" == "-u" ]]; then
            continue
        elif [[ "${arg}" == "-A" ]]; then
            continue
        elif [[ "${arg}" == "-"* ]]; then
            # Hand every flag bat lacks or reads differently (-v, -e, -t) to plain cat.
            command cat "${@}"
            return
        fi
    done

    # Pretty-print interactively; pass through plain cat for pipes and scripts.
    if [[ ! -t 1 ]]; then
        command cat "${@}"
    elif can_render_markdown "${@}"; then
        # Page only what overflows the screen, the way bat does.
        # Pin the width; glow otherwise wraps at its own default.
        # Close off stdin; glow otherwise reads it over the file.
        PAGER="less --RAW-CONTROL-CHARS --quit-if-one-screen" glow \
            --pager \
            --style="${markdown_style_file}" \
            --width="$(tput cols)" \
            "${1}" \
            <"/dev/null"
    elif [[ -n "${bat_cmd}" ]]; then
        "${bat_cmd}" --style=plain "${@}"
    else
        command cat "${@}"
    fi
}
alias cat="pretty_cat"

# Wrap `head' with `bat' for syntax-highlighted interactive output.
pretty_head() {
    local bat_cmd
    local line_count="10"
    local expects_line_count="false"
    local files=()
    local arg
    local file
    local separator=""

    bat_cmd="$(find_bat_command)"

    for arg in "${@}"; do
        if [[ "${expects_line_count}" == "true" ]]; then
            line_count="${arg}"
            expects_line_count="false"
        elif [[ "${arg}" == "-n" ]]; then
            expects_line_count="true"
        elif [[ "${arg}" == "--lines" ]]; then
            expects_line_count="true"
        elif [[ "${arg}" == "-n"* ]]; then
            line_count="${arg#-n}"
        elif [[ "${arg}" == "--lines="* ]]; then
            line_count="${arg#--lines=}"
        elif [[ "${arg}" =~ ^-[0-9]+$ ]]; then
            line_count="${arg#-}"
        elif [[ "${arg}" == "-"* ]]; then
            # Leave every other flag (bytes, quiet, stdin) to plain head.
            command head "${@}"
            return
        else
            files+=("${arg}")
        fi
    done

    # Pass through plain head for pipes, stdin and counts bat can't take (all but the last N).
    if [[ ! -t 1 ]]; then
        command head "${@}"
    elif [[ -z "${bat_cmd}" ]]; then
        command head "${@}"
    elif [[ "${#files[@]}" -eq 0 ]]; then
        command head "${@}"
    elif [[ ! "${line_count}" =~ ^[1-9][0-9]*$ ]]; then
        command head "${@}"
    elif [[ "${#files[@]}" -eq 1 ]]; then
        "${bat_cmd}" \
            --line-range=":${line_count}" \
            --paging="never" \
            --style="plain" \
            "${files[@]}"
    else
        # Label each file with head's own banner, a blank line between files.
        for file in "${files[@]}"; do
            printf '%s==> %s <==\n' "${separator}" "${file}"
            "${bat_cmd}" \
                --line-range=":${line_count}" \
                --paging="never" \
                --style="plain" \
                "${file}"
            separator=$'\n'
        done
    fi
}
alias head="pretty_head"
