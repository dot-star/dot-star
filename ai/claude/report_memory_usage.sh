#!/usr/bin/env bash
#
# Report what is using memory right now, in Activity Monitor's terms: the
# Memory Used breakdown, cached files, swap and pressure, then the apps with
# the largest footprint, each app's helper processes summed into it. Run it
# while the machine feels slow, so the snapshot catches the culprit.
#
# Usage: report_memory_usage.sh
#
# Sample output:
#   Pressure:       normal
#   Memory Used:    8,840 MB of 16,384 MB
#     App Memory:   4,170 MB
#     Wired Memory: 2,030 MB
#     Compressed:   1,720 MB
#   Cached Files:   5,520 MB
#   Swap Used:      142.44MB
#
#   Top apps by footprint (peak: the largest process's high-water mark):
#       1,234 MB  peak   2,119 MB   1 ghostty
#         892 MB  peak     660 MB  16 Google Chrome

set -euo pipefail

if [[ "$#" -ne 0 ]]; then
    echo "Usage: $(basename -- "$0")" >&2
    exit 2
fi

# Read a footprint only for processes resident above this size: footprint
# --all needs root and a smaller process can't move the totals.
readonly min_resident_kilobytes=30000
readonly top_app_count=12
readonly bytes_per_megabyte=1048576

export LC_ALL="en_US.UTF-8"

scratch_dir="$(mktemp -d)"
trap 'rm -rf -- "${scratch_dir}"' EXIT

megabytes_of_pages() {
    local pages="$1"
    local page_size="$2"

    echo $((pages * page_size / bytes_per_megabyte))
}

pressure_name() {
    local level="$1"

    if [[ "${level}" == "1" ]]; then
        echo "normal"
    elif [[ "${level}" == "2" ]]; then
        echo "warning"
    elif [[ "${level}" == "4" ]]; then
        echo "critical"
    else
        echo "unknown (${level})"
    fi
}

page_size="$(sysctl -n "vm.pagesize")"
internal_pages="$(sysctl -n "vm.page_pageable_internal_count")"
external_pages="$(sysctl -n "vm.page_pageable_external_count")"
purgeable_pages="$(sysctl -n "vm.page_purgeable_count")"
wired_pages="$(sysctl -n "vm.page_wired_count")"
compressor_bytes="$(sysctl -n "vm.compressor_bytes_used")"
physical_bytes="$(sysctl -n "hw.memsize")"
pressure_level="$(sysctl -n "kern.memorystatus_vm_pressure_level")"

# Read swap from its text form: the binary form is a C struct.
swap_used="$(
    sysctl -n "vm.swapusage" |
        sed -E 's/.*used = ([0-9.]+[A-Z]).*/\1/'
)"

app_megabytes="$(megabytes_of_pages $((internal_pages - purgeable_pages)) "${page_size}")"
wired_megabytes="$(megabytes_of_pages "${wired_pages}" "${page_size}")"
compressed_megabytes=$((compressor_bytes / bytes_per_megabyte))
used_megabytes=$((app_megabytes + wired_megabytes + compressed_megabytes))
cached_megabytes="$(megabytes_of_pages $((external_pages + purgeable_pages)) "${page_size}")"
physical_megabytes=$((physical_bytes / bytes_per_megabyte))

printf "Pressure:       %s\n" "$(pressure_name "${pressure_level}")"
printf "Memory Used:    %'d MB of %'d MB\n" "${used_megabytes}" "${physical_megabytes}"
printf "  App Memory:   %'d MB\n" "${app_megabytes}"
printf "  Wired Memory: %'d MB\n" "${wired_megabytes}"
printf "  Compressed:   %'d MB\n" "${compressed_megabytes}"
printf "Cached Files:   %'d MB\n" "${cached_megabytes}"
printf "Swap Used:      %sB\n" "${swap_used}"

# Map each large process to its app: the outermost ".app" in its path, so a
# helper counts toward its app, else the executable's name.
ps -U "${USER}" -o pid=,rss=,comm= |
    awk \
        -v min_rss="${min_resident_kilobytes}" \
        '$2 > min_rss {
            pid = $1
            $1 = ""
            $2 = ""
            sub(/^ +/, "")
            app = $0
            if (match(app, /[^\/]+\.app\//)) {
                app = substr(app, RSTART, RLENGTH - 5)
            } else {
                sub(/.*\//, "", app)
            }
            print pid "\t" app
        }' \
        >"${scratch_dir}/apps.tsv"

pids=()
while IFS=$'\t' read -r pid _; do
    pids+=("${pid}")
done <"${scratch_dir}/apps.tsv"

# Keep going past a process that exits between ps and footprint: footprint
# still writes the JSON for the rest.
footprint \
    --noCategories \
    --json "${scratch_dir}/footprint.json" \
    "${pids[@]}" \
    >/dev/null 2>&1 ||
    true

printf "\nTop apps by footprint (peak: the largest process's high-water mark):\n"
jq \
    --raw-output \
    --rawfile apps "${scratch_dir}/apps.tsv" \
    --argjson mb "${bytes_per_megabyte}" \
    --argjson limit "${top_app_count}" \
    '
    ($apps | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add) as $app_of_pid
    | .processes
    | group_by($app_of_pid[.pid | tostring] // .name)
    | map({
        app: ($app_of_pid[.[0].pid | tostring] // .[0].name),
        count: length,
        footprint: (map(.footprint) | add),
        peak: (map(.auxiliary.phys_footprint_peak) | max)
    })
    | sort_by(-.footprint)
    | .[:$limit][]
    | [(.footprint / $mb | floor), (.peak / $mb | floor), .count, .app]
    | @tsv
    ' \
    "${scratch_dir}/footprint.json" |
    while IFS=$'\t' read -r footprint_megabytes peak_megabytes count app; do
        printf \
            "  %'8d MB  peak %'8d MB  %2d %s\n" \
            "${footprint_megabytes}" \
            "${peak_megabytes}" \
            "${count}" \
            "${app}"
    done
