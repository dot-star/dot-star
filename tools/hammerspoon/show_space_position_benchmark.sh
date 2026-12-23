#!/usr/bin/env bash
#
# Measure how much CPU Hammerspoon and WindowServer spend animating a row of
# session dots, one ring per listed state, drawn by show_space_position.lua's
# own code through show_space_position_benchmark.lua: some rounds with the row
# animating, then as many with it gone, so the difference is the row's cost.
#
# Each figure is a share of one core. The live rows hold still for the whole
# run and move again once it ends, so their frames stay out of both totals.
# Close the demo panel and leave other animation alone while it runs, and keep
# the screen unlocked, since macOS skips drawing a locked screen.
#
# Usage:
#     show_space_position_benchmark.sh <frames_per_second|live> <states> <seconds_per_round> <rounds>
#
# Example:
#     show_space_position_benchmark.sh "live" "busy,busy,busy,ready,ready,decision" 15 3

set -euo pipefail

hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

if [[ "$#" -ne 4 ]]; then
    echo "Usage: show_space_position_benchmark.sh <frames_per_second|live> <states> <seconds_per_round> <rounds>" >&2
    exit 2
fi

frames_per_second="$1"
states="$2"
seconds_per_round="$3"
rounds="$4"

# Ask the live module for its rate, so measuring the live dots never names a number that could fall out of step with it.
if [[ "${frames_per_second}" == "live" ]]; then
    frames_per_second="$("${hammerspoon_cli}" -c "return showSpacePosition.FRAMES_PER_SECOND")"
fi

hammerspoon_pid="$(pgrep -x "Hammerspoon")"
windowserver_pid="$(pgrep -x "WindowServer")"

# Print the CPU seconds the process has used, from ps's [[hh:]mm:]ss.ss time.
cpu_seconds() {
    local pid="$1"

    ps -o "time=" -p "${pid}" |
        awk -F ":" '{ if (NF == 3) print $1 * 3600 + $2 * 60 + $3; else print $1 * 60 + $2 }'
}

# Print one line per round with each process's share of a core, labeled with the phase.
measure_rounds() {
    local phase="$1"
    local round
    local hammerspoon_before
    local hammerspoon_after
    local windowserver_before
    local windowserver_after

    for round in $(seq 1 "${rounds}"); do
        hammerspoon_before="$(cpu_seconds "${hammerspoon_pid}")"
        windowserver_before="$(cpu_seconds "${windowserver_pid}")"
        sleep "${seconds_per_round}"
        hammerspoon_after="$(cpu_seconds "${hammerspoon_pid}")"
        windowserver_after="$(cpu_seconds "${windowserver_pid}")"
        awk \
            -v phase="${phase}" \
            -v round="${round}" \
            -v seconds="${seconds_per_round}" \
            -v hammerspoon_before="${hammerspoon_before}" \
            -v hammerspoon_after="${hammerspoon_after}" \
            -v windowserver_before="${windowserver_before}" \
            -v windowserver_after="${windowserver_after}" \
            'BEGIN { printf "%-9s round %d  hammerspoon=%5.1f%%  windowserver=%5.1f%%\n", phase, round, (hammerspoon_after - hammerspoon_before) / seconds * 100, (windowserver_after - windowserver_before) / seconds * 100 }'
    done
}

# Turn "busy,ready" into the Lua list { 'busy', 'ready' }.
separator="', '"
states_lua="{ '${states//,/${separator}}' }"

stop_benchmark() {
    "${hammerspoon_cli}" -c "require('show_space_position_benchmark').stop()" >/dev/null
}

# Take the row down and let the live rows move again however the run ends, so an interrupted run never leaves either behind.
finish() {
    stop_benchmark
    "${hammerspoon_cli}" -c "showSpacePosition.holdLiveAnimation(false)" >/dev/null
}

trap finish EXIT

"${hammerspoon_cli}" -c "showSpacePosition.holdLiveAnimation(true)" >/dev/null
echo "Animating ${states} at ${frames_per_second} fps, live rows held still"
"${hammerspoon_cli}" -c "require('show_space_position_benchmark').start(${frames_per_second}, ${states_lua})" >/dev/null
measure_rounds "animating"
stop_benchmark
measure_rounds "still"
