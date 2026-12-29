#!/usr/bin/env bash
#
# Measure how much CPU Hammerspoon, WindowServer, WebKit and the Core Animation
# helper spend animating a
# row of session dots, one ring per listed state, drawn by each listed renderer
# through show_space_position_benchmark.lua: each round shows the row under
# every renderer in turn, then with it gone, so the difference is each
# renderer's cost and drift in the machine's load spreads across them all.
#
# Each figure is a share of one core; webkit sums every WebKit process, where a
# webview renderer does its drawing, and helper is the Core Animation helper's
# own process, whose frames the render server inside WindowServer draws. The live rows hold still for the whole run
# and move again once it ends, so their frames stay out of every total. Close
# the demo panel and leave other animation alone while it runs, and keep the
# screen unlocked, since macOS skips drawing a locked screen.
#
# Usage:
#     show_space_position_benchmark.sh <frames_per_second|live> <states> <seconds_per_round> <rounds> <renderers>
#
# Renderers:
#     canvas          the hs.canvas the live dots repaint every frame
#     canvas_cropped  the same frames copied onto a small canvas per moving ring
#     core_animation_bitmap   a native helper flipping through bitmaps of the frames, drawn up front
#     core_animation_bitmap_capped  the bitmap helper asking for no more ticks than frames
#     core_animation_capped   the stepped helper asking for no more ticks than frames
#     core_animation_stepped  a native helper whose Core Animation loops hold per frame
#     core_animation_smooth   a native helper whose Core Animation loops ease at the display's rate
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

# Build the Core Animation helper here rather than in Hammerspoon, where swiftc can stall the whole app.
if [[ "${renderers}" == *core_animation* ]]; then
    helper_source="$("${hammerspoon_cli}" -c "return require('show_space_position_webview').CORE_ANIMATION_SOURCE")"
    helper_binary="$("${hammerspoon_cli}" -c "return require('show_space_position_webview').CORE_ANIMATION_BINARY")"
    swiftc \
        -O \
        -o "${helper_binary}" \
        "${helper_source}"
fi

hammerspoon_pid="$(pgrep -x "Hammerspoon")"
windowserver_pid="$(pgrep -x "WindowServer")"

# Print a "pid seconds" line for each listed comma-separated pid still running, from ps's [[hh:]mm:]ss.ss time.
cpu_seconds() {
    local pids="$1"

    # Print nothing for an empty list, which ps rejects.
    if [[ -z "${pids}" ]]; then
        return
    fi
    {
        ps -o "pid=,time=" -p "${pids}" || true
    } |
        awk '{ parts = split($2, time, ":"); if (parts == 3) seconds = time[1] * 3600 + time[2] * 60 + time[3]; else seconds = time[1] * 60 + time[2]; print $1, seconds }'
}

# Print the CPU seconds used between two cpu_seconds snapshots, counting only pids in both, so a process that exits mid-round never subtracts its whole lifetime.
cpu_used() {
    local before="$1"
    local after="$2"

    awk \
        'NR == FNR { start[$1] = $2; next } ($1 in start) { total += $2 - start[$1] } END { print total + 0 }' \
        <(echo "${before}") \
        <(echo "${after}")
}

# Print the comma-separated pids of the Core Animation helper running now, or nothing when none runs.
helper_pids() {
    {
        pgrep -f "show_space_position_core_animation " || true
    } |
        paste -s -d "," -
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
    local helpers
    local helper_before
    local helper_after

    pids="$(webkit_pids)"
    helpers="$(helper_pids)"
    hammerspoon_before="$(cpu_seconds "${hammerspoon_pid}")"
    windowserver_before="$(cpu_seconds "${windowserver_pid}")"
    webkit_before="$(cpu_seconds "${pids}")"
    helper_before="$(cpu_seconds "${helpers}")"
    sleep "${seconds_per_round}"
    hammerspoon_after="$(cpu_seconds "${hammerspoon_pid}")"
    windowserver_after="$(cpu_seconds "${windowserver_pid}")"
    webkit_after="$(cpu_seconds "${pids}")"
    helper_after="$(cpu_seconds "${helpers}")"
    awk \
        -v phase="${phase}" \
        -v round="${round}" \
        -v seconds="${seconds_per_round}" \
        -v hammerspoon_used="$(cpu_used "${hammerspoon_before}" "${hammerspoon_after}")" \
        -v windowserver_used="$(cpu_used "${windowserver_before}" "${windowserver_after}")" \
        -v webkit_used="$(cpu_used "${webkit_before}" "${webkit_after}")" \
        -v helper_used="$(cpu_used "${helper_before}" "${helper_after}")" \
        'BEGIN { hammerspoon = hammerspoon_used / seconds * 100; windowserver = windowserver_used / seconds * 100; webkit = webkit_used / seconds * 100; helper = helper_used / seconds * 100; printf "%-22s round %d  hammerspoon=%5.1f%%  windowserver=%5.1f%%  webkit=%5.1f%%  helper=%5.1f%%  total=%5.1f%%\n", phase, round, hammerspoon, windowserver, webkit, helper, hammerspoon + windowserver + webkit + helper }' |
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
    '{ gsub(/= +/, "="); gsub(/%/, ""); phase = $1; count[phase]++; for (field = 4; field <= NF; field++) { split($field, pair, "="); sum[phase, pair[1]] += pair[2] } if (!(phase in order)) { order[phase] = ++phases; names[phases] = phase } } END { for (index_ = 1; index_ <= phases; index_++) { phase = names[index_]; printf "%-22s hammerspoon=%5.1f%%  windowserver=%5.1f%%  webkit=%5.1f%%  helper=%5.1f%%  total=%5.1f%%\n", phase, sum[phase, "hammerspoon"] / count[phase], sum[phase, "windowserver"] / count[phase], sum[phase, "webkit"] / count[phase], sum[phase, "helper"] / count[phase], sum[phase, "total"] / count[phase] } }' \
    "${results}"
