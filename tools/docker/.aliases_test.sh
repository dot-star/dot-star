#!/usr/bin/env bash

# Check that the docker wrapper runs its command once Docker is ready, and gives
# up with an error when Docker never gets there.
#
# Run: bash tools/docker/.aliases_test.sh

source "$(dirname -- "${BASH_SOURCE[0]}")/.aliases.sh"

SCRATCH_DIR="$(mktemp -d)"
export SCRATCH_DIR
export PATH="${SCRATCH_DIR}:${PATH}"
unset CLAUDE_CODE_SESSION_ID
OSTYPE="darwin"

# Stand in for docker: count the readiness checks and pass once enough have run.
cat >"${SCRATCH_DIR}/docker" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == "stats" ]]; then
    echo "check" >>"${SCRATCH_DIR}/checks"
    [[ "$(grep --count "check" "${SCRATCH_DIR}/checks")" -ge "${READY_AFTER_CHECKS}" ]]
else
    echo "ran $*"
fi
STUB
chmod +x "${SCRATCH_DIR}/docker"

# Stand in for opening the app, and let each wait pass a minute at once.
require_docker() { :; }
open() { :; }
sleep() { SECONDS=$((SECONDS + 60)); }

failures=0

assert_wrapper() {
    # Run the wrapper against a Docker ready after <ready_after_checks> checks.
    local label="$1"
    local expected_status="$2"
    local expected_text="$3"
    export READY_AFTER_CHECKS="$4"

    rm -f -- "${SCRATCH_DIR}/checks"

    local output
    local actual_status
    output="$(alias_docker "run" "foo" 2>&1)"
    actual_status=$?

    if [[ "${actual_status}" -eq "${expected_status}" && "${output}" == *"${expected_text}"* ]]; then
        echo "✓ ${label}"
    else
        echo "✗ ${label}"
        echo "    expected: ${expected_status}, ${expected_text}"
        echo "    actual:   ${actual_status}, ${output}"
        failures=$((failures + 1))
    fi
}

assert_wrapper "Docker already running" 0 "ran run foo" 1
assert_wrapper "Docker ready after a short wait" 0 "ran run foo" 3
assert_wrapper "Docker never ready" 1 "Docker never became ready" 1000

rm -r -- "${SCRATCH_DIR}"

if [[ "${failures}" -eq 0 ]]; then
    echo "pass"
else
    echo "fail: ${failures}"
    exit 1
fi
