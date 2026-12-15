#!/usr/bin/env bash
# Tests for block_trimmed_background_output.sh.
# Reads cases from block_trimmed_background_output_test_cases.json (each entry is
# {name, cmd, run_in_background, expected}). For each case, feeds a synthetic Claude Code
# PreToolUse payload to the hook and asserts whether it emits a deny decision
# or stays silent (fall-through to the normal permission flow).
#
# Run: bash ai/files/Users/user/.claude/hooks/block_trimmed_background_output_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/block_trimmed_background_output.sh"
CASES="${SCRIPT_DIR}/block_trimmed_background_output_test_cases.json"

# Stop when the hook is missing. A hook that fails to run emits nothing, which
# is indistinguishable from a fall-through, so every allow case would pass.
if [[ ! -x "${HOOK}" ]]; then
    echo "Missing hook: ${HOOK}"
    exit 1
fi

passes=0
fails=0
last_section=""

run_test() {
    local label="$1"
    local cmd="$2"
    local run_in_background="$3"
    local expect="$4"
    local out
    local actual

    out=$(
        command jq \
            --null-input \
            --arg cmd "${cmd}" \
            --argjson run_in_background "${run_in_background}" \
            '{tool_input: {command: $cmd, run_in_background: $run_in_background}}' |
            "${HOOK}"
    )

    if [[ -n "${out}" ]]; then
        actual=deny
    else
        actual=fall-through
    fi

    if [[ "${actual}" == "${expect}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %-15s %s\n" "[${actual}]" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  expected=%s got=%s  %s\n" "${expect}" "${actual}" "${label}"
    fi
}

# Read each case's fields NUL-separated, so a command holding a newline or tab
# reaches the hook as written rather than escaped the way @tsv would.
while
    IFS= read -r -d '' name &&
        IFS= read -r -d '' cmd &&
        IFS= read -r -d '' run_in_background &&
        IFS= read -r -d '' expected
do
    if [[ "${expected}" != "${last_section}" ]]; then
        if [[ -n "${last_section}" ]]; then
            echo ""
        fi

        if [[ "${expected}" == "deny" ]]; then
            echo "== Should DENY (a background command trimmed by its last stage) =="
        else
            echo "== Should FALL THROUGH (foreground, or no trailing trim) =="
        fi

        last_section="${expected}"
    fi

    run_test "${name}" "${cmd}" "${run_in_background}" "${expected}"
done < <(
    command jq \
        --raw-output0 \
        '.[] | .name, .cmd, (.run_in_background | tostring), .expected' \
        "${CASES}"
)

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
