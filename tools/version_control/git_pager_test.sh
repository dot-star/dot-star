#!/usr/bin/env bash
# Exercise git_pager.sh against stand-ins for delta, less and ov that print the
# arguments they get.
# Usage:
#   $ bash tools/version_control/git_pager_test.sh

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
stub_dir="$(command mktemp -d)"
trap 'rm -rf "${stub_dir}"' EXIT

mkdir "${stub_dir}/with_ov" "${stub_dir}/without_ov" "${stub_dir}/printing_ov"
for tool in "delta" "less" "ov"; do
    printf '#!/bin/bash\necho "%s $*"\n' "${tool}" >"${stub_dir}/with_ov/${tool}"
    chmod +x "${stub_dir}/with_ov/${tool}"
done
cp "${stub_dir}/with_ov/delta" "${stub_dir}/with_ov/less" "${stub_dir}/without_ov/"

# Hand each run an empty diff unless one is piped in, since the pager reads to the end of its input.
exec </dev/null

failures=0

expect_contains() {
    local label="${1}"
    local output="${2}"
    local expected="${3}"

    if [[ "${output}" == *"${expected}"* ]]; then
        echo "ok: ${label}"
    else
        echo "FAIL: ${label}: expected \"${expected}\" in:"
        echo "${output}"
        failures=$((failures + 1))
    fi
}

run_pager() {
    # Run the wrapper with only the named stand-ins and the system's own tools
    # on PATH, so an installed ov never answers for a missing one.
    local stubs="${1}"
    local diff_style="${2}"
    PATH="${stub_dir}/${stubs}:/usr/bin:/bin" /bin/bash "${script_dir}/git_pager.sh" "${diff_style}"
}

output="$(run_pager "with_ov" "")"
expect_contains "line diff renders with delta" "${output}" "delta --hunk-header-decoration-style none --pager"
expect_contains "line diff pins the hunk header" "${output}" "'--section-delimiter' '^•'"
expect_contains "line diff numbers its files" "${output}" "page_diff_with_file_positions.py' 'ov'"

output="$(run_pager "with_ov" "words")"
expect_contains "word diff skips delta" "${output}" "ov --config"
expect_contains "word diff pins the file heading" "${output}" "--section-delimiter ^diff --"

# Number a word diff's files on the way to ov, which this stand-in prints back.
printf '#!/bin/bash\ncat\n' >"${stub_dir}/printing_ov/ov"
chmod +x "${stub_dir}/printing_ov/ov"
word_diff=$'\e[34mdiff --git a/bar b/bar\e[m\n'
word_diff+=$'\e[34mdiff --git a/foo b/foo\e[m\n'
output="$(printf '%s' "${word_diff}" | run_pager "printing_ov" "words")"
expect_contains "word diff numbers its files" "${output}" "↑ 2 of 2   a/foo"

output="$(GIT_PAGER_BANNER_LINES=2 run_pager "with_ov" "words")"
expect_contains "banner lines stay pinned" "${output}" "--header 2"

output="$(run_pager "without_ov" "")"
expect_contains "line diff falls back to delta's pager" "${output}" "delta "

output="$(run_pager "without_ov" "words")"
expect_contains "word diff falls back to less" "${output}" "less --quit-if-one-screen"

if [[ "${failures}" -gt 0 ]]; then
    exit 1
fi
