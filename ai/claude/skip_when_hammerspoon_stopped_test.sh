#!/usr/bin/env bash

# Check that the window cleanup scripts skip quietly while Hammerspoon isn't
# running and still fail loudly when it's running but can't be reached.
#
# Run: bash ai/claude/skip_when_hammerspoon_stopped_test.sh

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
hooks_path="files/Users/user/.claude/hooks"

sandbox="$(mktemp -d)"
trap 'rm -rf -- "${sandbox}"' EXIT

# Point HOME at the sandbox, so the scripts log there rather than to the real logs.
export HOME="${sandbox}/home"

# Name macOS and a terminal app, so the scripts get past their other skips on any machine.
export OSTYPE="darwin"
export __CFBundleIdentifier="com.example.terminal"

mkdir -p "${HOME}" "${sandbox}/bin" "${sandbox}/ai/claude" "${sandbox}/ai/${hooks_path}"
cp "${script_dir}/../${hooks_path}/claude_state_dir."* "${sandbox}/ai/${hooks_path}/"

# Stand in for a Hammerspoon client that can't reach the app.
cat >"${sandbox}/bin/hs" <<'STUB'
#!/usr/bin/env bash
exit 69
STUB

# Stand in for the process lookup, answering whatever the case under test sets.
cat >"${sandbox}/bin/pgrep" <<'STUB'
#!/usr/bin/env bash
exit "${STUB_PGREP_STATUS}"
STUB
chmod +x "${sandbox}/bin/hs" "${sandbox}/bin/pgrep"
export PATH="${sandbox}/bin:${PATH}"

failures=0

# Run <script> while Hammerspoon is "stopped" or "running" but unreachable, then
# compare its last log line and check it printed an error only when it failed.
#   assert_run "skips quietly" "stopped" 0 "skipped: ..." "<script>.sh" [<arg> ...]
assert_run() {
    local label="$1"
    local hammerspoon_state="$2"
    local expected_status="$3"
    local expected_log="$4"
    local script="$5"
    shift 5

    local pgrep_status=0
    if [[ "${hammerspoon_state}" == "stopped" ]]; then
        pgrep_status=1
    fi

    # Swap in the stand-in client, since the scripts call the real one by absolute path.
    local copy="${sandbox}/ai/claude/${script}"
    sed "s|^hammerspoon_cli=.*|hammerspoon_cli=\"${sandbox}/bin/hs\"|" "${script_dir}/${script}" >"${copy}"

    local status_code
    local output
    if output="$(STUB_PGREP_STATUS="${pgrep_status}" bash "${copy}" "$@" 2>&1)"; then
        status_code=0
    else
        status_code=$?
    fi

    local last_log
    last_log="$(find "${HOME}" -name "${script%.sh}.log" -exec tail -n 1 {} +)"

    local problem=""
    if [[ "${status_code}" != "${expected_status}" ]]; then
        problem="exited ${status_code}, expected ${expected_status}"
    elif [[ "${last_log}" != *"${expected_log}" ]]; then
        problem="logged \"${last_log}\", expected \"${expected_log}\""
    elif [[ "${expected_status}" == 0 && -n "${output}" ]]; then
        problem="printed \"${output}\", expected nothing"
    elif [[ "${expected_status}" != 0 && -z "${output}" ]]; then
        problem="printed nothing, expected an error"
    fi

    if [[ -z "${problem}" ]]; then
        echo "✓ ${script} ${label}"
    else
        echo "✗ ${script} ${label}: ${problem}"
        failures=$((failures + 1))
    fi
}

assert_run "skips quietly while Hammerspoon is stopped" \
    "stopped" 0 "skipped: Hammerspoon isn't running" "minimize_own_window.sh"
assert_run "fails loudly when a running Hammerspoon can't be reached" \
    "running" 1 "failed: Hammerspoon couldn't run the minimize" "minimize_own_window.sh"
assert_run "skips quietly while Hammerspoon is stopped" \
    "stopped" 0 "skipped: Hammerspoon isn't running" "follow_closed_full_screen_space.sh" "on-close"
assert_run "fails loudly when a running Hammerspoon can't be reached" \
    "running" 1 "failed: Hammerspoon couldn't run the hop" "follow_closed_full_screen_space.sh" "on-close"

if [[ "${failures}" -gt 0 ]]; then
    echo "${failures} failed"
    exit 1
fi
