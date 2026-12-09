#!/usr/bin/env bash
# Tests for shell_quote, save_fork_task, fork_task_argument, fork_terminal_app and session_window_id in fork_session_window.inc.sh.
# Quotes each sample, then asserts the result is valid UTF-8 (osascript rejects
# anything else with error -1700) and that bash and zsh both read it back as the
# original. Run under macOS's /bin/bash to cover the bash 3.2 the hooks run on.
#
# Run: bash ai/files/Users/user/.claude/hooks/fork_session_window_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/fork_session_window.inc.sh"

passes=0
fails=0

run_test() {
    local label="$1"
    local sample="$2"
    local quoted
    local from_bash
    local from_zsh

    quoted=$(shell_quote "${sample}")
    if ! printf '%s' "${quoted}" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then
        fails=$((fails + 1))
        printf "  FAIL  invalid UTF-8: %s  %s\n" "${quoted}" "${label}"
        return
    fi

    from_bash=$(bash -c "printf '%s' ${quoted}")
    from_zsh=$(zsh -c "printf '%s' ${quoted}")
    if [[ "${from_bash}" == "${sample}" ]] && [[ "${from_zsh}" == "${sample}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  bash=%s zsh=%s  %s\n" "${from_bash}" "${from_zsh}" "${label}"
    fi
}

echo "== shell_quote round-trips through bash ${BASH_VERSION} and zsh =="
run_test "plain words" "add a retry to the upload"
run_test "multibyte character" '" ⌥ Option + D" reads like 3 keys to press'
run_test "single quotes" "it's a 'quoted' task"
run_test "shell metacharacters" 'dollar $HOME `backtick` $(date) \backslash ! bang'
run_test "newline" $'two\nlines'
run_test "empty string" ""

task_dir=$(mktemp -d)
trap 'rm -r "${task_dir}"' EXIT

run_task_argument_test() {
    local label="$1"
    local sample="$2"
    local task_file
    local argument
    local from_bash
    local from_zsh

    task_file=$(save_fork_task "${task_dir}" "${sample}")
    argument=$(fork_task_argument "${task_file}")
    if LC_ALL=C grep --quiet '[^ -~]' <<<"${argument}"; then
        fails=$((fails + 1))
        printf "  FAIL  non-ASCII argument: %s  %s\n" "${argument}" "${label}"
        return
    fi

    from_bash=$(bash -c "printf '%s' ${argument}")
    from_zsh=$(zsh -c "printf '%s' ${argument}")
    if [[ "${from_bash}" == "${sample}" ]] && [[ "${from_zsh}" == "${sample}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  bash=%s zsh=%s  %s\n" "${from_bash}" "${from_zsh}" "${label}"
    fi
}

echo ""
echo "== fork_task_argument types only ASCII and reads back the task =="
run_task_argument_test "plain words" "add a retry to the upload"
run_task_argument_test "box-drawing characters" $'┌ ▸ staged 1 file\n└ · pending'
run_task_argument_test "single quotes" "it's a 'quoted' task"
run_task_argument_test "shell metacharacters" 'dollar $HOME `backtick` $(date) \backslash ! bang'

run_terminal_app_test() {
    local label="$1"
    local term_program="$2"
    local ghostty_resources_dir="$3"
    local expected="$4"
    local actual

    # Leave each variable unset when its sample is empty, the way a session without it sees the environment.
    actual=$(
        unset TERM_PROGRAM GHOSTTY_RESOURCES_DIR
        if [[ -n "${term_program}" ]]; then
            export TERM_PROGRAM="${term_program}"
        fi
        if [[ -n "${ghostty_resources_dir}" ]]; then
            export GHOSTTY_RESOURCES_DIR="${ghostty_resources_dir}"
        fi
        fork_terminal_app
    )
    if [[ "${actual}" == "${expected}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  got \"%s\", expected \"%s\"  %s\n" "${actual}" "${expected}" "${label}"
    fi
}

echo ""
echo "== fork_terminal_app picks the window's terminal app =="
run_terminal_app_test "Ghostty shell" "ghostty" "/Applications/Ghostty.app/Contents/Resources/ghostty" "ghostty"
run_terminal_app_test "Terminal.app shell" "Apple_Terminal" "" "Apple_Terminal"
run_terminal_app_test "background session started from Ghostty" "" "/Applications/Ghostty.app/Contents/Resources/ghostty" "ghostty"
run_terminal_app_test "no known terminal" "" "" ""

run_session_window_id_test() {
    local label="$1"
    local record="$2"
    local expected="$3"
    local records_dir
    local actual

    # Write no record file when the sample is empty, the way a session that never recorded a window leaves none.
    records_dir=$(mktemp -d "${task_dir}/records.XXXXXX")
    if [[ -n "${record}" ]]; then
        printf '%s' "${record}" >"${records_dir}/12345678-90ab-cdef-1234-567890abcdef.window"
    fi

    if ! actual=$(session_window_id "${records_dir}" "12345678-90ab-cdef-1234-567890abcdef"); then
        actual="(none)"
    fi
    if [[ "${actual}" == "${expected}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  got \"%s\", expected \"%s\"  %s\n" "${actual}" "${expected}" "${label}"
    fi
}

echo ""
echo "== session_window_id reads the window the session recorded =="
run_session_window_id_test "Ghostty record" "12345 com.mitchellh.ghostty" "12345"
run_session_window_id_test "Terminal.app record" "12345" "12345"
run_session_window_id_test "no record" "" "(none)"
run_session_window_id_test "record without a window id" "com.mitchellh.ghostty" "(none)"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
