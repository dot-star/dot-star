#!/usr/bin/env bash
# Tests for resolve_session_to_name.sh.
# Points HOME at fixture registry files and asserts what the resolver prints
# and whether it exits cleanly for each terminal name or id it is handed.
#
# Run: bash ai/files/Users/user/.claude/hooks/resolve_session_to_name_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOLVER="${SCRIPT_DIR}/resolve_session_to_name.sh"

# Stop when the resolver is missing, since every failure case would pass.
if [[ ! -x "${RESOLVER}" ]]; then
    echo "Missing resolver: ${RESOLVER}"
    exit 1
fi

fixture_home="$(mktemp -d)"
trap 'rm -r "${fixture_home}"' EXIT
mkdir -p "${fixture_home}/.claude/sessions"

# Write one registry file; a live session gets this test's own pid so the liveness check finds it running.
write_registry() {
    local file="$1"
    local pid="$2"
    local name="$3"
    local session_id="$4"

    command jq \
        --null-input \
        --arg pid "${pid}" \
        --arg name "${name}" \
        --arg session_id "${session_id}" \
        '{pid: ($pid | tonumber), name: $name, sessionId: $session_id} | if .name == "" then del(.name) else . end' \
        >"${fixture_home}/.claude/sessions/${file}"
}

# Find a pid nothing runs under, for a session that has exited.
dead_pid=99999
while kill -0 "${dead_pid}" 2>/dev/null; do
    dead_pid=$((dead_pid - 1))
done

write_registry "1.json" "$$" "foo-12" "abcdef12-3456-7890-abcd-ef1234567890"
write_registry "2.json" "$$" "bar-34" "12345678-90ab-cdef-1234-567890abcdef"
write_registry "3.json" "$$" "baz-56" "12345679-90ab-cdef-1234-567890abcdef"
write_registry "4.json" "${dead_pid}" "gone-78" "fedcba98-7654-3210-fedc-ba9876543210"
write_registry "5.json" "$$" "" "bcdef123-4567-890a-bcde-f1234567890a"
write_registry "6.json" "${PPID}" "qux-90" "cdef1234-5678-90ab-cdef-1234567890ab"

# Stand in for ps, since the suite runs with no terminal of its own: put this
# test's sessions on one terminal and its parent's on another.
mkdir "${fixture_home}/bin"
cat >"${fixture_home}/bin/ps" <<PS
#!/usr/bin/env bash
case "\$*" in
"-o tty= -p $$")
    echo "ttys003 "
    ;;
"-o tty= -p ${PPID}")
    echo "ttys004 "
    ;;
*)
    exit 1
    ;;
esac
PS
chmod +x "${fixture_home}/bin/ps"
export PATH="${fixture_home}/bin:${PATH}"

export HOME="${fixture_home}"

passes=0
fails=0

# Report one run by its exit status and whether its stdout or stderr carries the expected text.
run_test() {
    local label="$1"
    local id="$2"
    local expected_status="$3"
    local expected_text="$4"
    local output
    local actual_status

    output="$("${RESOLVER}" "${id}" 2>&1)"
    actual_status="$?"

    if [[ "${actual_status}" != "${expected_status}" ]]; then
        fails=$((fails + 1))
        printf "  FAIL  %s: exit %s, expected %s (%s)\n" "${label}" "${actual_status}" "${expected_status}" "${output}"
    elif [[ "${output}" != *"${expected_text}"* ]]; then
        fails=$((fails + 1))
        printf "  FAIL  %s: missing %s in %s\n" "${label}" "${expected_text}" "${output}"
    else
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    fi
}

echo "== Should RESOLVE =="
run_test "short id the statusline shows" "abcdef1" 0 "foo-12"
run_test "full id" "abcdef12-3456-7890-abcd-ef1234567890" 0 "foo-12"
run_test "id capitalized by dictation" "ABCDEF1" 0 "foo-12"
run_test "terminal name" "ttys004" 0 "qux-90"
run_test "terminal name capitalized by dictation" "TTYS004" 0 "qux-90"

echo ""
echo "== Should REFUSE =="
run_test "id no session carries" "0000000" 2 "No live session matches"
run_test "id of a session that exited" "fedcba9" 2 "No live session matches"
run_test "prefix two live sessions share" "1234567" 3 "Several live sessions match"
run_test "terminal no session runs on" "ttys005" 2 "No live session matches"
run_test "start of a terminal name" "ttys00" 2 "No live session matches"
run_test "terminal two live sessions share" "ttys003" 3 "Several live sessions match"
run_test "registry file missing its name" "bcdef12" 4 "lacks a name field"
run_test "empty id" "" 1 "Empty session reference"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
