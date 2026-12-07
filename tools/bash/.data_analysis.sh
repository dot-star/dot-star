pretty_diff_filter() {
    # Pipe diff conditionally through the highlight chain based on installed tools.
    if $DIFF_HIGHLIGHT_INSTALLED && $COLORDIFF_INSTALLED; then
        diff_highlight | colordiff
    elif $COLORDIFF_INSTALLED; then
        colordiff
    else
        cat
    fi
}

alias_before_after() {
    # Edit files to run a comparison and display live diff.

    local before_file_name="/tmp/before.txt"
    local after_file_name="/tmp/after.txt"

    touch "${before_file_name}" "${after_file_name}"
    edit "${before_file_name}" "${after_file_name}"

    cd "/tmp/" ||
        return

    # Run once initially to show the current diff.
    diff --unified "${before_file_name}" "${after_file_name}" |
        pretty_diff_filter

    # Run repeatedly to update the diff displayed as the files are modified.
    while :; do
        wd
        exit_code="${?}"
        if [[ "${exit_code}" -eq 0 ]]; then
            diff --unified "${before_file_name}" "${after_file_name}" |
                pretty_diff_filter
        else
            return "${exit_code}"
        fi
    done
}
alias ab="alias_before_after"
alias ba="alias_before_after"

from_clipboard() {
    # Usage:
    #   $ from_clipboard | jq
    #   $ fc | jq

    # TODO: Add support for non-macos
    pbpaste
}
alias fc="from_clipboard"

clipboard() {
    # Remove trailing newline from stdin and copy it to the clipboard.
    if which "xsel" &>/dev/null; then
        perl -p -e 'chomp if eof' | xsel --clipboard
    elif which "pbcopy" &>/dev/null; then
        perl -p -e 'chomp if eof' | pbcopy
    fi
}
alias cb="clipboard"
alias clip="clipboard"
alias copy="clipboard"

count_lines() {
    # $ echo -n "a\nb\nc" | wc -l
    # 2
    #
    # $ echo -n "a\nb\nc" | awk 'NF' | wc -l
    # 3
    if which "gwc" &>/dev/null; then
        awk 'NF' |
            gwc --lines
    else
        awk 'NF' |
            wc --lines
    fi
}
alias lines_count="count_lines"
alias wcl="count_lines"

difference() {
    local use_json_normalization=false
    local ignore_line_endings=false
    local -a line_ending_flags=()

    # Auto-detect a pair of JSON files and normalize key order before diffing,
    # so reordered keys do not show up as fake differences.
    local is_valid_json="jq empty"
    if [[ -f "${1}" ]] && [[ -f "${2}" ]] && command -v jq &>/dev/null; then
        if $is_valid_json "${1}" &>/dev/null && $is_valid_json "${2}" &>/dev/null; then
            use_json_normalization=true
        fi
    fi

    if $use_json_normalization; then
        diff_result="$(diff --unified <(jq --sort-keys . "${1}") <(jq --sort-keys . "${2}"))"
        exit_code="${?}"
    else
        # Ignore carriage returns when only one file uses Windows line endings.
        # Without this, every line shows as changed with no visible difference.
        if [[ -f "${1}" ]] && [[ -f "${2}" ]]; then
            if line_endings_differ "${1}" "${2}"; then
                ignore_line_endings=true
                line_ending_flags+=("--strip-trailing-cr")
            fi
        fi

        # Compare symlinks by target rather than following them, so a
        # dangling or looping link is not an error.
        diff_result="$(
            diff \
                "${line_ending_flags[@]}" \
                --exclude='.git' \
                --no-dereference \
                --recursive \
                --unified \
                "${1}" \
                "${2}"
        )"
        exit_code="${?}"
    fi

    # Show the differences even when diff also hit an error, since an
    # unreadable path doesn't stop it comparing the rest.
    if [[ -n "${diff_result}" ]]; then
        if [[ -t 1 ]]; then
            echo "${diff_result}" | pretty_diff_filter | less -R
        else
            echo "${diff_result}"
        fi
    fi

    # Print the notice after the pager closes, since less would cover it.
    if $ignore_line_endings; then
        echo "↩️ Ignored line endings: one file uses Windows line endings, the other Unix."
    fi

    if [[ "${exit_code}" -eq 0 ]]; then
        echo "⚖️ No differences found."
        if [[ -f "${1}" ]] && [[ -f "${2}" ]]; then
            md5sum "${1}" "${2}"
        fi
    elif [[ "${exit_code}" -eq 2 ]]; then
        echo "Error running diff."
    fi

    return "${exit_code}"
}

line_endings_differ() {
    local first_uses_crlf=false
    local second_uses_crlf=false

    if uses_crlf_line_endings "${1}"; then
        first_uses_crlf=true
    fi

    if uses_crlf_line_endings "${2}"; then
        second_uses_crlf=true
    fi

    [[ "${first_uses_crlf}" != "${second_uses_crlf}" ]]
}

uses_crlf_line_endings() {
    grep --quiet $'\r$' "${1}"
}

diff_line_numbers() {
    # Usage:
    #   diff_line_numbers $filename1 $start1 $stop1 $filename2 $start2 $stop2
    #   diff_line_numbers file1.py 80 142 file2.py 144 229
    #
    # TODO: Add support for
    #   diff_line_numbers $start1 $stop1 $start2 $stop2 $filename

    if [[ $# == 0 ]]; then
        echo "Syntax:"
        echo "$ diff_line_numbers filename1 start stop filename2 start stop"
        return
    fi

    file_1_name="${1}"
    file_1_start="${2}"
    file_1_end="${3}"

    file_2_name="${4}"
    file_2_start="${5}"
    file_2_end="${6}"

    diff \
        --recursive \
        --unified \
        <(sed -n "${file_1_start}","${file_1_end}p" "${file_1_name}") \
        <(sed -n "${file_2_start}","${file_2_end}p" "${file_2_name}") |
        if $DIFF_HIGHLIGHT_INSTALLED; then
            diff_highlight
        else
            cat
        fi |
        if $COLORDIFF_INSTALLED; then
            colordiff
        else
            cat
        fi |
        less -R
}
alias diff_line_numbers="diff_line_numbers"

# Wrap jq command to allow debugging a jq filter interactively.
# To use, run `jq $filename'. Press return when the desired filter has been
# entered. The entered filter will be displayed and put in the clipboard for
# immediate use.
alias_jq() {
    require_jq

    export JQ_COLORS="1;37:0;33:0;33:0;31:0;32:1;39:1;39"

    if [[ -f "/opt/homebrew/bin/jq" ]]; then
        jq_bin="/opt/homebrew/bin/jq"

    elif [[ -f "/usr/local/bin/jq" ]]; then
        jq_bin="/usr/local/bin/jq"

    else
        jq_bin=""
    fi

    if [[ -z "${jq_bin}" ]]; then
        echo "Error: jq not found"
        which jq
        return
    fi

    # Detect when a file has been passed to jq. Require a terminal too: fzf
    # draws the explorer on one, so without it the call would hang.
    if [[ $# -eq 1 ]] && [[ -f "${1}" ]] && [[ -t 2 ]]; then
        use_preview=true
        file_path="${1}"

    # Handle piped input with no filter (e.g. "$ cat response.json | jq").
    # Leave any filter or flags the caller passed to jq itself.
    elif [[ $# -eq 0 ]] && [[ ! -t 0 ]] && [[ -t 2 ]]; then
        use_preview=true
        file_path="$(mktemp).json"

        # Read stdin into variable.
        local input="$(</dev/stdin)"

        # Handle formatting the string representation of a python dictionary as
        # well.
        #
        # Both supported:
        #   $ echo "{'errors': [{'override': None, 'message': 'An error occurred.', 'code': None}]}" | jq
        #   $ echo '{"errors": [{"override": null, "message": "An error occurred.", "code": null}]}' | jq
        script="
import ast
import json
import sys

stdin = sys.stdin.read()
try:
    result = ast.literal_eval(stdin)
except ValueError:
    pass
except SyntaxError:
    pass
else:
    formatted = json.dumps(result, indent=4, sort_keys=False)
    print(formatted)
"
        formatted="$(echo -E "${input}" | python3 -c "${script}")"
        exit_code="${?}"

        # echo "exit_code: ${exit_code}"
        if [[ "${exit_code}" -eq 0 ]] && [[ ! -z "${formatted}" ]]; then
            input="${formatted}"
        fi

        # Write stdin to temporary file.
        # Use -E to avoid duplicate newlines in the resulting file.
        echo -E "${input}" >"${file_path}"

    else
        use_preview=false
    fi

    # echo "input: <<<${input}>>>"
    # echo "use_preview: ${use_preview}"

    if [[ "${use_preview}" == true ]]; then
        # echo "using preview"

        # Start fzf finder with an initial query of "." to avoid error on
        # initial load:
        #   jq: error: Top-level program not given (try ".")
        #   jq: 1 compile error
        local query="."

        # Open an interactive view for entering a jq filter and viewing the
        # result in the fzf preview window.
        jq_filter=$(
            echo "" |
                fzf \
                    --info=hidden \
                    --preview "cat \"${file_path}\" | jq --color-output {q}" \
                    --preview-window=up:100,wrap \
                    --print-query \
                    --query="${query}"
        )
        if [[ -z "${jq_filter}" ]]; then
            echo "(no filter submitted)"
            return
        fi

        # Display a preview of the file using the selected jq filter.
        echo "$ jq -C \"${jq_filter}\" \"${file_path}\" | head"
        "${jq_bin}" -C "${jq_filter}" "${file_path}" | head

        # Put the selected jq filter in the clipboard.
        echo "${jq_filter}" | clip

        # Display the selected jq filter.
        echo ""
        echo "jq filter (also in clipboard):"
        echo "${jq_filter}"

    else
        # echo "not using preview"

        "${jq_bin}" "${@}"
    fi
}
alias jq="alias_jq"
alias pretty="alias_jq"

is_valid_json() {
    # Succeed when the file parses as JSON. Bypass the "jq" alias (alias_jq).
    command jq empty "${1}" &>/dev/null
}

sort_json() {
    # Alphabetize the keys of one or more JSON files in place, along with every
    # array holding nothing but non-flag strings.
    # Usage:
    #   $ jsonsort file.json

    require_jq

    if [[ $# -eq 0 ]]; then
        echo "Usage: jsonsort <file.json> [file.json ...]"
        return 1
    fi

    # Sort every array whose items are all strings. Leave an array alone when it
    # sits under an "args" key or holds an item starting with "-", so argv lists
    # ("args": ["run", "build"], ["-y", "pkg"]) keep their order. Compare by code
    # point via jq's own "sort", so every capitalized item leads and "mcp__*"
    # trails, matching what "sort" gives outside jq.
    local jq_sort_arrays='
        def sort_arrays($key):
            if type == "object" then
                with_entries(.key as $child_key | .value |= sort_arrays($child_key))
            elif type == "array" then
                map(sort_arrays($key))
                | if $key != "args" and all(type == "string") and all(startswith("-") | not) then
                      sort
                  else
                      .
                  end
            else
                .
            end;
        sort_arrays("")
    '

    local file
    for file in "${@}"; do
        if [[ ! -f "${file}" ]]; then
            echo "Error: not a file: ${file}"
            return 1
        elif ! is_valid_json "${file}"; then
            echo "Error: invalid JSON: ${file}"
            return 1
        fi

        # jq cannot edit in place, so sort into a temp file then move it back.
        # Declare separately: "local x=$(...)" would mask mktemp's exit code.
        local tmp_file
        tmp_file="$(mktemp)" || {
            echo "Error: failed to create temp file"
            return 1
        }

        if command jq --sort-keys "${jq_sort_arrays}" "${file}" >"${tmp_file}"; then
            mv "${tmp_file}" "${file}"
            echo "✅ Sorted ${file}"
        else
            rm --force "${tmp_file}"
            echo "Error: failed to sort ${file}"
            return 1
        fi
    done
}
alias json_sort="sort_json"
alias jsonsort="sort_json"
alias jsort="sort_json"

conditional_sort() {
    # Route ".json" filenames to "sort_json" (jsonsort); send everything else to
    # the real "sort".
    # Usage:
    #   $ sort settings.json

    # Pass a bare "sort" with no arguments to the real "sort" so it reads stdin.
    if [[ $# -eq 0 ]]; then
        command sort "${@}"
        return
    fi

    # Hand off to the real "sort" for any flag or non-".json" argument, so
    # "sort -n nums.json" and "sort plain.txt" still line-sort.
    local arg
    for arg in "${@}"; do
        if [[ "${arg}" == -* || "${arg}" != *.json ]]; then
            command sort "${@}"
            return
        fi
    done

    # Alphabetize the keys of the ".json" files in place via jsonsort.
    sort_json "${@}"
}
alias sort="conditional_sort"
