#!/usr/bin/env bash
#
# Measure how much CPU Hammerspoon, WindowServer and WebKit spend animating a
# row of session dots, one ring per listed state, drawn by each listed renderer
# through show_space_position_benchmark.lua: each round shows the row under
# every renderer in turn, then with it gone, so the difference is each
# renderer's cost and drift in the machine's load spreads across them all.
#
# Each figure is a share of one core; webkit sums every WebKit process, where a
# webview renderer does its drawing. The live rows hold still for the whole run
# and move again once it ends, so their frames stay out of every total. Close
# the demo panel and leave other animation alone while it runs, and keep the
# screen unlocked, since macOS skips drawing a locked screen.
#
# Usage:
#     show_space_position_benchmark.sh <frames_per_second|live> <states> <seconds_per_round> <rounds> <renderers>
#
# Renderers:
#     canvas          the hs.canvas the live dots repaint every frame
#     flipbook        a webview stepping through snapshots of the live frames
#     rotate_stepped  a webview spinning a snapshot of each arc, held per frame
#     rotate_smooth   a webview spinning a snapshot of each arc, eased at the display's rate
#     svg_stepped     a webview turning SVG of the live elements, held per frame
#     svg_smooth      a webview turning SVG of the live elements, eased at the display's rate
#
# Add "_cropped" to any webview renderer (flipbook_cropped) to give each moving
# ring a webview of its own, over the row's still canvases.
#
# Example:
#     show_space_position_benchmark.sh "live" "busy,busy,busy,ready,ready,decision" 15 3 "canvas,flipbook,svg_stepped,svg_smooth"

set -euo pipefail

hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

if [[ "$#" -ne 5 ]]; then
    echo "Usage: show_space_position_benchmark.sh <frames_per_second|live> <states> <seconds_per_round> <rounds> <renderers>" >&2
    exit 2
fi

frames_per_second="$1"
states="$2"
seconds_per_round="$3"
rounds="$4"
renderers="$5"

# Ask the live module for its rate, so measuring the live dots never names a number that could fall out of step with it.
if [[ "${frames_per_second}" == "live" ]]; then
    frames_per_second="$("${hammerspoon_cli}" -c "return showSpacePosition.FRAMES_PER_SECOND")"
fi

hammerspoon_pid="$(pgrep -x "Hammerspoon")"
windowserver_pid="$(pgrep -x "WindowServer")"

# Print the CPU seconds the listed comma-separated pids have used together, from ps's [[hh:]mm:]ss.ss time; skip any that exited.
cpu_seconds() {
    local pids="$1"

    {
        ps -o "time=" -p "${pids}" || true
    } |
        awk -F ":" '{ if (NF == 3) total += $1 * 3600 + $2 * 60 + $3; else total += $1 * 60 + $2 } END { print total + 0 }'
}

# Print the comma-separated pids of every WebKit process running now.
webkit_pids() {
    pgrep -f "com.apple.WebKit" | paste -s -d "," -
}

# Turn "busy,ready" into the Lua list { 'busy', 'ready' }.
separator="', '"
states_lua="{ '${states//,/${separator}}' }"

results="$(mktemp)"

# Measure one round of `phase` and print its line, saving it for the summary.
measure_round() {
    local phase="$1"
    local round="$2"
    local pids
    local hammerspoon_before
    local hammerspoon_after
    local windowserver_before
    local windowserver_after
    local webkit_before
    local webkit_after

    pids="$(webkit_pids)"
    hammerspoon_before="$(cpu_seconds "${hammerspoon_pid}")"
    windowserver_before="$(cpu_seconds "${windowserver_pid}")"
    webkit_before="$(cpu_seconds "${pids}")"
    sleep "${seconds_per_round}"
    hammerspoon_after="$(cpu_seconds "${hammerspoon_pid}")"
    windowserver_after="$(cpu_seconds "${windowserver_pid}")"
    webkit_after="$(cpu_seconds "${pids}")"
    awk \
        -v phase="${phase}" \
        -v round="${round}" \
        -v seconds="${seconds_per_round}" \
        -v hammerspoon_before="${hammerspoon_before}" \
        -v hammerspoon_after="${hammerspoon_after}" \
        -v windowserver_before="${windowserver_before}" \
        -v windowserver_after="${windowserver_after}" \
        -v webkit_before="${webkit_before}" \
        -v webkit_after="${webkit_after}" \
        'BEGIN { hammerspoon = (hammerspoon_after - hammerspoon_before) / seconds * 100; windowserver = (windowserver_after - windowserver_before) / seconds * 100; webkit = (webkit_after - webkit_before) / seconds * 100; printf "%-22s round %d  hammerspoon=%5.1f%%  windowserver=%5.1f%%  webkit=%5.1f%%  total=%5.1f%%\n", phase, round, hammerspoon, windowserver, webkit, hammerspoon + windowserver + webkit }' |
        tee -a "${results}"
}

stop_benchmark() {
    "${hammerspoon_cli}" -c "require('show_space_position_benchmark').stop()" >/dev/null
}

# Take the row down and let the live rows move again however the run ends, so an interrupted run never leaves either behind.
finish() {
    stop_benchmark
    "${hammerspoon_cli}" -c "showSpacePosition.holdLiveAnimation(false)" >/dev/null
    rm -f "${results}"
}

trap finish EXIT

"${hammerspoon_cli}" -c "showSpacePosition.holdLiveAnimation(true)" >/dev/null
echo "Animating ${states} at ${frames_per_second} fps under ${renderers}, live rows held still"
read -r -a renderer_list <<<"${renderers//,/ }"
renderer_count="${#renderer_list[@]}"
for round in $(seq 1 "${rounds}"); do
    # Start each round at a different renderer, so whatever the first slot costs (a cold start, a settling machine) spreads across them all.
    offset=$(((round - 1) * renderer_count / rounds))
    for slot in $(seq 0 $((renderer_count - 1))); do
        renderer="${renderer_list[$(((slot + offset) % renderer_count))]}"
        "${hammerspoon_cli}" -c "require('show_space_position_benchmark').start(${frames_per_second}, ${states_lua}, '${renderer}')" >/dev/null

        # Let a webview load its page and start animating before counting.
        sleep 2
        measure_round "${renderer}" "${round}"
        stop_benchmark
    done

    # Let a closed webview's processes wind down before counting the row gone.
    sleep 2
    measure_round "still" "${round}"
done

echo
echo "Average per renderer:"
awk \
    '{ gsub(/= +/, "="); gsub(/%/, ""); phase = $1; count[phase]++; for (field = 4; field <= NF; field++) { split($field, pair, "="); sum[phase, pair[1]] += pair[2] } if (!(phase in order)) { order[phase] = ++phases; names[phases] = phase } } END { for (index_ = 1; index_ <= phases; index_++) { phase = names[index_]; printf "%-22s hammerspoon=%5.1f%%  windowserver=%5.1f%%  webkit=%5.1f%%  total=%5.1f%%\n", phase, sum[phase, "hammerspoon"] / count[phase], sum[phase, "windowserver"] / count[phase], sum[phase, "webkit"] / count[phase], sum[phase, "total"] / count[phase] } }' \
    "${results}"
