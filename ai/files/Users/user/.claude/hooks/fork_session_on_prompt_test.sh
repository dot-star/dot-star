#!/usr/bin/env bash
# Tests for fork_session_on_prompt.sh.
# Reads cases from fork_session_on_prompt_test_cases.json (each entry is
# {name, prompt, expected}). For each case, feeds a synthetic Claude Code
# UserPromptSubmit payload to the hook and asserts whether it forks or lets the
# prompt pass through to the session.
#
# Run: bash ai/files/Users/user/.claude/hooks/fork_session_on_prompt_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/fork_session_on_prompt.sh"
CASES="${SCRIPT_DIR}/fork_session_on_prompt_test_cases.json"

# Stop when the hook is missing. A hook that fails to run emits nothing, which
# is indistinguishable from a pass-through, so every pass-through case would pass.
if [[ ! -x "${HOOK}" ]]; then
    echo "Missing hook: ${HOOK}"
    exit 1
fi

source "${SCRIPT_DIR}/claude_session_dir.inc.sh"

# Key the session id on this run's process ID, so a suite running alongside can't delete its session dir.
session_id="fo$(printf '%05d' "$(($$ % 100000))")-0000-0000-0000-000000000000"

# Create the session dir the hook saves fork tasks in, so a fork case gets as far as the terminal check.
session_dir=$(claude_session_dir "${session_id}")
if [[ ! -d "${session_dir}" ]]; then
    mkdir -p -- "${session_dir}"
    trap 'rm -r -- "${session_dir}"' EXIT
fi

passes=0
fails=0
last_section=""

run_test() {
    local label="$1"
    local prompt="$2"
    local expect="$3"
    local task_file="$4"
    local out
    local actual

    # Run outside Ghostty and Terminal.app, so a matched prompt gets blocked before any window opens.
    out=$(
        command jq \
            --null-input \
            --arg prompt "${prompt}" \
            --arg session_id "${session_id}" \
            '{prompt: $prompt, session_id: $session_id, transcript_path: "/tmp/transcript.jsonl", cwd: "/tmp"}' |
            CLAUDE_FORK_TASK_FILE="${task_file}" \
                TERM_PROGRAM=not-ghostty \
                "${HOOK}"
    )

    # Count only the terminal check's block as a fork, so a case failing earlier (an unsaved task) can't pass as one.
    if [[ -z "${out}" ]]; then
        actual=pass-through
    elif [[ "${out}" == *"only works under Ghostty or Terminal.app"* ]]; then
        actual=fork
    else
        actual="blocked early: ${out}"
    fi

    if [[ "${actual}" == "${expect}" ]]; then
        passes=$((passes + 1))
        printf "  PASS  %-15s %s\n" "[${actual}]" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  expected=%s got=%s  %s\n" "${expect}" "${actual}" "${label}"
    fi
}

# Read every case's fields from one jq call, split on NUL, since a prompt may hold a tab or newline that TSV would split.
while
    IFS= read -r -d '' name &&
        IFS= read -r -d '' prompt &&
        IFS= read -r -d '' expected
do

    if [[ "${expected}" != "${last_section}" ]]; then
        if [[ -n "${last_section}" ]]; then
            echo ""
        fi

        if [[ "${expected}" == "fork" ]]; then
            echo "== Should FORK (fork alone, fork or f followed by a task, or miss alone or followed by a comment) =="
        else
            echo "== Should PASS THROUGH (bare f, fold picks, no fork prefix, or a GitHub Actions run link) =="
        fi

        last_section="${expected}"
    fi

    run_test "${name}" "${prompt}" "${expected}" ""
done < <(
    command jq \
        --raw-output0 \
        '.[] | .name, .prompt, .expected' \
        "${CASES}"
)

# Hand the fork its task file, as open_fork_window does, then send the task as the fork's first and second prompt.
task_file="${session_dir}/handed_over_task"
printf '%s' "miss" >"${task_file}"

echo ""
echo "== Fork lets the handed-over task through once, then forks on it again =="
run_test "handed-over miss as the fork's first prompt" "miss" "pass-through" "${task_file}"
if [[ -e "${task_file}" ]]; then
    fails=$((fails + 1))
    printf "  FAIL  task file still there after the first prompt\n"
else
    passes=$((passes + 1))
    printf "  PASS  task file deleted after the first prompt\n"
fi
run_test "miss typed later in the fork" "miss" "fork" "${task_file}"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
