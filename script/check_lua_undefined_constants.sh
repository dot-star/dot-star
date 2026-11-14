#!/usr/bin/env bash
# Check that every ALL_CAPS constant a Lua file reads is defined in that file.
#
# A misspelled or deleted constant reads as a global, which Lua quietly turns
# into nil. Lowercase globals are skipped, since Hammerspoon modules share
# those across files (`hs`, `showSpacePosition`).
#
# Run: bash script/check_lua_undefined_constants.sh <file.lua> [<file.lua> ...]

set -u

fails=0

# Print each ALL_CAPS global the compiled chunk touches with the given opcode (GETTABUP reads, SETTABUP writes).
list_globals() {
    local opcode="$1"
    local file="$2"

    luac -l -p "${file}" |
        grep --only-matching --extended-regexp "${opcode}"'[^;]*; _ENV "[A-Z][A-Z0-9_]*"' |
        grep --only-matching --extended-regexp '"[A-Z][A-Z0-9_]*"' |
        tr -d '"' |
        sort --unique
}

for file in "$@"; do
    undefined="$(
        comm -23 \
            <(list_globals "GETTABUP" "${file}") \
            <(list_globals "SETTABUP" "${file}")
    )"
    if [[ -n "${undefined}" ]]; then
        fails=$((fails + 1))
        while IFS= read -r name; do
            echo "${file}: reads undefined constant ${name}"
        done <<<"${undefined}"
    fi
done

if [[ "${fails}" -gt 0 ]]; then
    exit 1
fi
