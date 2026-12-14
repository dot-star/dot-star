#!/usr/bin/env bash
# Exercise the commit views `dfl` (git_diff_last) and `d <hash>` (rc_diff) show
# over a throwaway repo and assert each commit renders readably.
# Usage:
#   $ bash tools/version_control/.aliases_commit_diff_test.sh [<checkout to test>]

set -euo pipefail

# Default to the checkout this script lives in.
checkout="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
version_control_aliases="${checkout}/tools/version_control/.aliases.sh"

repo="$(command mktemp -d)"

# Point HOME at the checkout under test, since the word diff renderer runs from
# "${HOME}/.dot-star".
fake_home="$(command mktemp -d)"
ln -s "${checkout}" "${fake_home}/.dot-star"
trap 'rm -rf "${repo}" "${fake_home}"' EXIT

cd "${repo}"
git init \
    --quiet \
    --initial-branch=master \
    .

# Name an author for every commit and merge, since the bare git config here
# has none.
export GIT_AUTHOR_NAME="Sample Author"
export GIT_AUTHOR_EMAIL="sample@sample.invalid"
export GIT_COMMITTER_NAME="Sample Author"
export GIT_COMMITTER_EMAIL="sample@sample.invalid"

commit_all() {
    local message="${1}"

    git add --all
    git commit \
        --quiet \
        --message="${message}"
}

echo "Keep every paragraph on one line so a single changed word rewrites the whole line in a line diff." >prose.md
commit_all "sample:base"
echo "Keep every paragraph on one line so a single reworded token rewrites the whole line in a line diff." >prose.md
commit_all "sample:reword"
reword_commit="$(git rev-parse --short HEAD)"

# Resolve a conflicting merge by hand, so its combined diff has a hunk to show.
echo "shared line" >merged.txt
commit_all "sample:merge-base"
git checkout --quiet -b "side"
echo "side line" >merged.txt
commit_all "sample:side"
git checkout --quiet "master"
echo "master line" >merged.txt
commit_all "sample:master"
git merge --quiet "side" >/dev/null 2>&1 || true

# Stop when the merge never started, since the commit below would then record
# an ordinary commit and the merge test would pass without a merge.
if ! git rev-parse --quiet --verify "MERGE_HEAD" >/dev/null; then
    echo "FAIL: setup: the conflicting merge never started"
    exit 1
fi

echo "resolved line" >merged.txt
commit_all "sample:merge"
merge_commit="$(git rev-parse --short HEAD)"

# Reindent a block while changing one line in it, so whitespace-only lines
# outnumber the real change.
seq 1 30 >indented.txt
commit_all "sample:unindented"
seq 1 30 |
    sed 's/^/    /' |
    sed 's/^    15$/    fifteen/' >indented.txt
commit_all "sample:reindent"
reindent_commit="$(git rev-parse --short HEAD)"

render() {
    (
        source "${version_control_aliases}" 2>/dev/null
        clear() {
            :
        }

        # Keep going past a failed render, so its error lands in the assertion's
        # output rather than ending the suite.
        HOME="${fake_home}" GIT_PAGER="cat" "${@}" 2>&1 || true
    )
}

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

expect_missing() {
    local label="${1}"
    local output="${2}"
    local unexpected="${3}"

    if [[ "${output}" == *"${unexpected}"* ]]; then
        echo "FAIL: ${label}: unexpected \"${unexpected}\" in:"
        echo "${output}"
        failures=$((failures + 1))
    else
        echo "ok: ${label}"
    fi
}

output="$(render git_diff_last "${reword_commit}")"
expect_contains "dfl switches a reword to a word diff" "${output}" "word diff"

output="$(render git_diff_last --inline "${reword_commit}")"
expect_missing "dfl --inline skips the word diff" "${output}" "word diff"
expect_contains "dfl --inline shows the removed line" "${output}" "-Keep every paragraph"

output="$(render git_diff_last --words "${reword_commit}")"
expect_contains "dfl --words names why it switched" "${output}" "asked for with --words"
expect_contains "word diff without delta styles paints delta's default background" "${output}" "48;2;63;0;1m"

# Quote the color the way a hand-edited gitconfig often does.
output="$(
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="delta.minus-style"
    export GIT_CONFIG_VALUE_0='syntax "#800000"'
    render git_diff_last --words "${reword_commit}"
)"
expect_contains "word diff paints a quoted delta style's color" "${output}" "48;2;128;0;0m"

output="$(render git_diff_last "${merge_commit}")"
expect_contains "dfl shows a merge's combined diff" "${output}" "diff --cc merged.txt"

output="$(render rc_diff "${reindent_commit}")"
expect_contains "d <hash> hides a reindent's whitespace-only lines" "${output}" "whitespace-heavy diff"
expect_contains "d <hash> keeps the real change" "${output}" "fifteen"

output="$(render rc_diff --full "${reindent_commit}")"
expect_missing "d --full <hash> shows every reindented line" "${output}" "whitespace-heavy diff"

output="$(render rc_diff --inline "${reword_commit}")"
expect_missing "d --inline <hash> skips the word diff" "${output}" "word diff"

if [[ "${failures}" -gt 0 ]]; then
    exit 1
fi
