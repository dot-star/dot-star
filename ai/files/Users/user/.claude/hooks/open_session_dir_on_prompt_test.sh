#!/usr/bin/env bash
# Tests for open_session_dir_on_prompt.sh.
# Feeds a synthetic UserPromptSubmit payload to the hook with a stub `open` on
# the PATH, so no real window opens, and asserts the hook's answer and what it
# opened.
#
# Run: bash ai/files/Users/user/.claude/hooks/open_session_dir_on_prompt_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/open_session_dir_on_prompt.sh"
SESSION_ID="12345678-90ab-cdef-1234-567890abcdef"
SESSION_DIR="/tmp/claude/1234567"
OPENED_ANSWER="{\"decision\":\"block\",\"reason\":\"Opened ${SESSION_DIR}.\"}"
FAILED_ANSWER="{\"decision\":\"block\",\"reason\":\"Couldn't open \\\"${SESSION_DIR}\\\": no such dir\"}"

# Stop when the hook is missing, since its silence would pass every pass-through case.
if [[ ! -x "${HOOK}" ]]; then
    echo "Missing hook: ${HOOK}"
    exit 1
fi

stub_dir=$(mktemp -d)
trap 'rm -r -- "${stub_dir}"' EXIT

passes=0
fails=0

# Write a stub `open` that records its arguments, then exits with the given status.
write_open_stub() {
    local exit_status="$1"

    {
        printf '#!/usr/bin/env bash\n'
        printf 'printf "%%s" "$*" >"%s/opened"\n' "${stub_dir}"
        printf 'if [[ %d -ne 0 ]]; then\n' "${exit_status}"
        printf '    echo "no such dir" >&2\n'
        printf 'fi\n'
        printf 'exit %d\n' "${exit_status}"
    } >"${stub_dir}/open"
    chmod +x "${stub_dir}/open"
}

run_test() {
    local label="$1"
    local prompt="$2"
    local open_exit_status="$3"
    local expected_answer="$4"
    local expected_opened="$5"
    local answer
    local opened=""

    write_open_stub "${open_exit_status}"
    answer=$(
        command jq \
            --null-input \
            --arg "prompt" "${prompt}" \
            --arg "session_id" "${SESSION_ID}" \
            '{prompt: $prompt, session_id: $session_id}' |
            PATH="${stub_dir}:${PATH}" "${HOOK}"
    )

    if [[ -f "${stub_dir}/opened" ]]; then
        opened=$(cat "${stub_dir}/opened")
        rm -- "${stub_dir}/opened"
    fi

    if [[ "${answer}" != "${expected_answer}" ]]; then
        fails=$((fails + 1))
        printf "  FAIL  answer=%q expected=%q  %s\n" "${answer}" "${expected_answer}" "${label}"
    elif [[ "${opened}" != "${expected_opened}" ]]; then
        fails=$((fails + 1))
        printf "  FAIL  opened=%q expected=%q  %s\n" "${opened}" "${expected_opened}" "${label}"
    else
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    fi
}

echo "== Should OPEN the session dir and block =="
run_test "bare O" "O" 0 "${OPENED_ANSWER}" "${SESSION_DIR}"
run_test "O with a trailing space" "O " 0 "${OPENED_ANSWER}" "${SESSION_DIR}"

echo ""
echo "== Should BLOCK with the error when the dir won't open =="
run_test "bare O with open failing" "O" 1 "${FAILED_ANSWER}" "${SESSION_DIR}"

echo ""
echo "== Should PASS THROUGH =="
run_test "lowercase o, which can pick a menu option" "o" 0 "" ""
run_test "O followed by words, which means omit" "O the last line" 0 "" ""
run_test "a word starting with O" "Opts" 0 "" ""
run_test "O on a line of a longer prompt" $'hello\nO' 0 "" ""
run_test "empty prompt" "" 0 "" ""

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
