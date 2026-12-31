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

# Print each ALL_CAPS global a luac listing touches with the given opcode (GETTABUP reads, SETTABUP writes).
list_globals() {
    local opcode="$1"
    local listing="$2"

    printf '%s\n' "${listing}" |
        grep --only-matching --extended-regexp "${opcode}"'[^;]*; _ENV "[A-Z][A-Z0-9_]*"' |
        grep --only-matching --extended-regexp '"[A-Z][A-Z0-9_]*"' |
        tr -d '"' |
        sort --unique
}

for file in "$@"; do
    # Fail a file luac can't list (no luac installed, a syntax error), since an empty listing reads as clean.
    if ! listing="$(luac -l -p "${file}")"; then
        fails=$((fails + 1))
        echo "${file}: not checked, since luac failed"
        continue
    fi

    undefined="$(
        comm -23 \
            <(list_globals "GETTABUP" "${listing}") \
            <(list_globals "SETTABUP" "${listing}")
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
