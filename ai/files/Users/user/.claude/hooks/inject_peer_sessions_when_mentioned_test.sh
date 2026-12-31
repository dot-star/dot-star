#!/usr/bin/env bash
# Tests for inject_peer_sessions_when_mentioned.sh.
# Reads cases from inject_peer_sessions_when_mentioned_test_cases.json (each
# entry is {name, prompt, expected}). For each case, feeds a synthetic Claude
# Code UserPromptSubmit payload to the hook and asserts whether it injects the
# peer list or lets the prompt pass through untouched.
#
# Run: bash ai/files/Users/user/.claude/hooks/inject_peer_sessions_when_mentioned_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/inject_peer_sessions_when_mentioned.sh"
CASES="${SCRIPT_DIR}/inject_peer_sessions_when_mentioned_test_cases.json"

# Stop when the hook is missing. A hook that fails to run emits nothing, which
# is indistinguishable from a pass-through, so every pass-through case would pass.
if [[ ! -x "${HOOK}" ]]; then
    echo "Missing hook: ${HOOK}"
    exit 1
fi

# Point HOME at fixture registry files, so the run never depends on which real sessions are live.
fixture_home="$(mktemp -d)"
trap 'rm -r "${fixture_home}"' EXIT
mkdir -p "${fixture_home}/.claude/sessions"

# Give the peer this test's own pid, so the hook's liveness check finds it running.
command jq \
    --null-input \
    --arg pid "$$" \
    '{pid: ($pid | tonumber), name: "foo-12", sessionId: "abcdef12-3456-7890-abcd-ef1234567890", cwd: "/tmp/foo", status: "idle"}' \
    >"${fixture_home}/.claude/sessions/1.json"

# Leave out the name, as a Claude Code upgrade renaming the field would.
command jq \
    --null-input \
    --arg pid "${PPID}" \
    '{pid: ($pid | tonumber), sessionId: "bcdef123-4567-890a-bcde-f1234567890a", cwd: "/tmp/bar", status: "idle"}' \
    >"${fixture_home}/.claude/sessions/2.json"

export HOME="${fixture_home}"

# Stand in for ps, since the suite runs with no terminal of its own.
mkdir "${fixture_home}/bin"
cat >"${fixture_home}/bin/ps" <<PS
#!/usr/bin/env bash
if [[ "\$*" == "-o tty= -p $$" ]]; then
    echo "ttys003 "
else
    exit 1
fi
PS
chmod +x "${fixture_home}/bin/ps"
export PATH="${fixture_home}/bin:${PATH}"

passes=0
fails=0
last_section=""

# Feed the hook a prompt that mentions a peer and echo the context it injects.
injected_context() {
    local prompt="$1"

    command jq \
        --null-input \
        --arg prompt "${prompt}" \
        '{prompt: $prompt, session_id: "12345678-90ab-cdef-1234-567890abcdef", cwd: "/tmp"}' |
        "${HOOK}" |
        command jq --raw-output '.hookSpecificOutput.additionalContext'
}

# Report one fixture check by whether the injected context carries the expected text.
check_context() {
    local label="$1"
    local expected_text="$2"
    local context="$3"

    if [[ "${context}" == *"${expected_text}"* ]]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s: missing %s\n" "${label}" "${expected_text}"
    fi
}

run_test() {
    local label="$1"
    local prompt="$2"
    local expect="$3"
    local out
    local actual

    out=$(
        command jq \
            --null-input \
            --arg prompt "${prompt}" \
            '{prompt: $prompt, session_id: "12345678-90ab-cdef-1234-567890abcdef", cwd: "/tmp"}' |
            "${HOOK}"
    )

    # Count an injection only when the context carries the peer-list header, so a malformed payload can't pass as one.
    if [[ "${out}" == *"Live peer sessions on this machine"* ]]; then
        actual=inject
    elif [[ -z "${out}" ]]; then
        actual=pass-through
    else
        actual="unexpected output: ${out}"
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

        if [[ "${expected}" == "inject" ]]; then
            echo "== Should INJECT (the prompt mentions another session) =="
        else
            echo "== Should PASS THROUGH (no other session mentioned) =="
        fi

        last_section="${expected}"
    fi

    run_test "${name}" "${prompt}" "${expected}"
done < <(
    command jq \
        --raw-output0 \
        '.[] | .name, .prompt, .expected' \
        "${CASES}"
)

echo ""
echo "== Should REPORT the fixture registry =="
context="$(injected_context "go find the other session")"
check_context "lists a live peer" "- foo-12 (idle) in /tmp/foo" "${context}"
check_context "lists the peer's id" "  id: abcdef12-3456-7890-abcd-ef1234567890" "${context}"
check_context "flags a registry file missing its name" "2.json lacks a name or sessionId field" "${context}"

echo ""
echo "== Should RESOLVE sessions named in the prompt =="
context="$(injected_context "tell abcdef1")"
check_context "names the session an id prefix points at" "- abcdef1 is session \"foo-12\"" "${context}"
context="$(injected_context "tell /dev/ttys003 to rebase")"
check_context "names the session a terminal points at" "- ttys003 is session \"foo-12\"" "${context}"
context="$(injected_context "tell bcdef12")"
check_context "reports an id that resolves to no name" "- bcdef12 didn't resolve: " "${context}"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
