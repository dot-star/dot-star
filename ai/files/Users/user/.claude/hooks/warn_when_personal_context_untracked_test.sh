#!/usr/bin/env bash
# Tests for warn_when_personal_context_untracked.sh.
#
# Builds throwaway repos holding personal context docs in every git state
# (clean, edited, staged, renamed, untracked, ignored, in a subdirectory, in a
# second repo, outside any repo), links them into a throwaway contexts dir and
# asserts the hook's exact report.
#
# Run: bash ai/files/Users/user/.claude/hooks/warn_when_personal_context_untracked_test.sh

set -u

# Drop the repo pointers git hands a hook, or `git -C <scratch> init` reinitializes the real repo as bare.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_PREFIX
unset GIT_WORK_TREE

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/warn_when_personal_context_untracked.sh"

passes=0
fails=0

tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${tmp}"' EXIT

# Run git in a fixture repo without the user's global hooks or identity.
fixture_git() {
    local repo="$1"
    shift

    git \
        -C "${repo}" \
        -c core.hooksPath="/dev/null" \
        -c user.name="Fixture" \
        -c user.email="fixture@localhost" \
        "$@" >/dev/null
}

check() {
    local label="$1"
    local expected="$2"
    local actual="$3"

    if [ "${actual}" = "${expected}" ]; then
        passes=$((passes + 1))
        printf '  PASS  %s\n' "${label}"
    else
        fails=$((fails + 1))
        printf '  FAIL  %s\n--- expected\n%s\n--- actual\n%s\n' "${label}" "${expected}" "${actual}"
    fi
}

run_hook() {
    local contexts="$1"

    CLAUDE_CONTEXTS_DIR="${contexts}" bash "${HOOK}" </dev/null
}

repo="${tmp}/repo"
second_repo="${tmp}/second"
outside="${tmp}/outside"
contexts="${tmp}/contexts"
mkdir -p "${repo}/sub" "${second_repo}" "${outside}" "${contexts}"
fixture_git "${repo}" init --quiet
fixture_git "${second_repo}" init --quiet

for name in clean edited staged old-name unlinked unlinked.meta; do
    printf '# %s\n' "${name}" >"${repo}/private-${name}.md"
done
printf '# sub\n' >"${repo}/sub/private-sub.md"
mkdir -p "${repo}/private-folder"
printf '# folder\n' >"${repo}/private-folder/notes.md"
printf 'private-ignored.md\n' >"${repo}/.gitignore"
fixture_git "${repo}" add -- .
fixture_git "${repo}" commit --quiet --message "Add fixtures"
printf '# second\n' >"${second_repo}/private-second.md"
fixture_git "${second_repo}" add -- .
fixture_git "${second_repo}" commit --quiet --message "Add fixtures"

check "empty contexts dir stays silent" "" "$(run_hook "${contexts}")"

for name in clean edited staged old-name unlinked; do
    ln -s "${repo}/private-${name}.md" "${contexts}/private-${name}.md"
done
ln -s "${repo}/sub/private-sub.md" "${contexts}/private-sub.md"
ln -s "${repo}/private-folder" "${contexts}/private-folder"
ln -s "${second_repo}/private-second.md" "${contexts}/private-second.md"
printf '# regular\n' >"${contexts}/private-regular.md"
check "clean links, a regular file and an unlinked .meta.md stay silent" "" "$(run_hook "${contexts}")"

printf 'edit\n' >>"${repo}/private-edited.md"
printf 'edit\n' >>"${repo}/sub/private-sub.md"
printf 'edit\n' >>"${repo}/private-folder/notes.md"
printf 'edit\n' >>"${repo}/private-staged.md"
fixture_git "${repo}" add -- private-staged.md
fixture_git "${repo}" mv -- private-old-name.md private-renamed.md
printf '# untracked\n' >"${repo}/private-untracked.md"
printf '# ignored\n' >"${repo}/private-ignored.md"
printf '# outside\n' >"${outside}/private-outside.md"

rm -f "${contexts}/private-old-name.md" "${contexts}/private-unlinked.md"
ln -s "${repo}/private-missing.md" "${contexts}/private-dangling.md"
ln -s "${repo}/private-ignored.md" "${contexts}/private-ignored.md"
ln -s "${outside}/private-outside.md" "${contexts}/private-outside.md"
ln -s "${repo}/private-renamed.md" "${contexts}/private-renamed.md"
ln -s "${repo}/private-untracked.md" "${contexts}/private-untracked.md"

expected="🔴 Personal context docs not banked in their repo or not linked into dot-star (it ignores the symlinks, so only that repo shows them):"$'\n'
expected+="dangling: ${contexts}/private-dangling.md -> ${repo}/private-missing.md"$'\n'
expected+="uncommitted edits: ${repo}/private-edited.md"$'\n'
expected+="uncommitted edits: ${repo}/private-folder"$'\n'
expected+="untracked: ${repo}/private-ignored.md"$'\n'
expected+="outside any git repo: ${outside}/private-outside.md"$'\n'
expected+="uncommitted edits: ${repo}/private-renamed.md"$'\n'
expected+="uncommitted edits: ${repo}/private-staged.md"$'\n'
expected+="uncommitted edits: ${repo}/sub/private-sub.md"$'\n'
expected+="untracked: ${repo}/private-untracked.md"$'\n'
expected+="unlinked: ${repo}/private-unlinked.md (ln -s '${repo}/private-unlinked.md' '${contexts}/private-unlinked.md')"

# Append a marker inside the substitution, so the report's final newline survives the comparison.
check "reports each problem link, then each unlinked source doc" "${expected}"$'\n|' "$(
    run_hook "${contexts}"
    printf '|'
)"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [ "${fails}" -gt 0 ]; then
    exit 1
fi
