#!/usr/bin/env bash

# Warn the user on screen before a live test that typing or clicking would
# spoil, then tell them when it's over.
#
# Usage:
#   show_hands_off_notice.sh "start" "<what the test watches>"
#   show_hands_off_notice.sh "finish"
#
# Example, with the test skipped when the user never lets go:
#   show_hands_off_notice.sh "start" "Watching which tab stays selected" &&
#       run_the_test
#   show_hands_off_notice.sh "finish"
#
# "start" returns once the countdown has ended and its notice is off the screen,
# so a screenshot taken next never shows it. Every keypress, click or pointer
# move restarts the count.
#
# Exits 1 when the user kept typing or Hammerspoon can't show the notice, 2 on a
# usage error.

set -euo pipefail

hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

# Run a call on the notice module, killing and retrying a client that never gets
# its reply, which its own timeout misses. Use perl, since macOS has no `timeout`.
call_notice() {
    local call="$1"
    local attempt

    for attempt in 1 2; do
        if perl \
            -e 'alarm(shift); exec(@ARGV)' \
            5 \
            "${hammerspoon_cli}" \
            -q \
            -c "return require('show_hands_off_notice').${call}"; then
            return 0
        fi
    done

    return 1
}

fail_unreachable() {
    echo "show_hands_off_notice.sh: Hammerspoon couldn't show the notice. Check it's running with require('hs.ipc') in ~/.hammerspoon/init.lua (./install.sh adds it)." >&2
    exit 1
}

usage() {
    echo 'usage: show_hands_off_notice.sh "start" "<what the test watches>" | "finish"' >&2
    exit 2
}

mode="${1:-}"
reason="${2:-}"

if [[ "${mode}" != "start" && "${mode}" != "finish" ]]; then
    usage
elif [[ "${mode}" == "start" && -z "${reason}" ]]; then
    usage
elif [[ ! -x "${hammerspoon_cli}" ]]; then
    fail_unreachable
fi

if [[ "${mode}" == "finish" ]]; then
    if ! call_notice "finish()" >/dev/null; then
        fail_unreachable
    fi
    exit 0
fi

# Encode the reason, so a quote in it can't end the Lua string.
encoded_reason="$(printf '%s' "${reason}" | base64 | tr -d '\n')"
if ! call_notice "start(hs.base64.decode('${encoded_reason}'))" >/dev/null; then
    fail_unreachable
fi

while true; do
    if ! state="$(call_notice "state()")"; then
        fail_unreachable
    elif [[ "${state}" == "clear" ]]; then
        exit 0
    elif [[ "${state}" == "still in use" ]]; then
        echo "show_hands_off_notice.sh: the keyboard or mouse stayed in use, so the test shouldn't run yet." >&2
        exit 1
    elif [[ "${state}" != "counting" ]]; then
        echo "show_hands_off_notice.sh: the countdown was lost (state \"${state}\"), likely to a Hammerspoon reload." >&2
        exit 1
    fi
    sleep 0.5
done
