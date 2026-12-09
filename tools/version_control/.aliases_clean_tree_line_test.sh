#!/usr/bin/env bash
# Exercise the clean-tree mark end to end: render `s` in a throwaway clone with
# nothing else to report and assert the clean mark is all it prints, then add an
# unpushed commit and assert the warning replaces it, then track the upstream
# and assert git's in-sync line drops.
# Usage:
#   $ bash tools/version_control/.aliases_clean_tree_line_test.sh [<checkout to test>]

set -euo pipefail

# Default to the checkout this script lives in.
checkout="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
version_control_aliases="${checkout}/tools/version_control/.aliases.sh"

repo="$(command mktemp -d)"
remote="${repo}.remote"
worktree="${repo}.linked"
trap 'rm -rf "${repo}" "${remote}" "${worktree}"' EXIT

git init \
    --quiet \
    --bare \
    --initial-branch="master" \
    "${remote}"

cd "${repo}"
git init \
    --quiet \
    --initial-branch="master" \
    .
git remote add "origin" "${remote}"

commit_sample() {
    local subject="${1}"

    git \
        -c user.name="test" \
        -c user.email="test@example.com" \
        commit \
        --quiet \
        --allow-empty \
        --message="${subject}"
}

# Render through the real function, stripping color so lines compare as text.
render() {
    (
        source "${version_control_aliases}" 2>/dev/null

        # Pin the width, so the clean mark's rule has a known length.
        COLUMNS=30
        clear() {
            :
        }

        # Load the default-branch lookup the worktree list calls, which lives in the bash aliases.
        eval "$(sed -n '/^git_default_branch() {$/,/^}$/p' "${checkout}/tools/bash/.aliases.sh")"

        # Stub the session list, which lives in another aliases file; pass its
        # worktree rows through so a linked worktree still lists.
        claude_session_list_render() {
            local worktree_rows="${5}"

            if [[ -n "${worktree_rows}" ]]; then
                printf '%s\n' "${worktree_rows}"
            fi
        }
        rc_status
    ) |
        sed $'s/\033\\[[0-9;]*m//g'
}

# Match the clean mark at the pinned width: its rule runs out to column 30.
clean_mark="━━━ 🟢 Clean. ━━━━━━━━━━━━━━━━"

failures=0

check() {
    local label="${1}"
    local want="${2}"
    local got="${3}"

    if [[ "${got}" == "${want}" ]]; then
        echo "ok: ${label}"
    else
        echo "FAIL: ${label}"
        echo "  want: ${want}"
        echo "  got:  ${got}"
        failures=$((failures + 1))
    fi
}

# Push the only commit, so the clean line has nothing to share the screen with.
commit_sample "sample:pushed"
git push \
    --quiet \
    "origin" \
    "master"

output="$(render)"
check "clean mark prints when alone" "${clean_mark}" "${output}"

commit_sample "sample:unpushed"

output="$(render)"
if grep --quiet --fixed-strings -- "nothing to commit" <<<"${output}"; then
    check "clean line drops beside the unpushed warning" "no clean line" "clean line present"
elif grep --quiet --fixed-strings -- "🟢 Clean." <<<"${output}"; then
    check "clean mark stays off beside the unpushed warning" "no clean mark" "clean mark present"
else
    check "clean line and mark drop beside the unpushed warning" "neither" "neither"
fi

first_line="$(head -n 1 <<<"${output}")"
check "output opens on the warning, not a blank line" " Warning : There are unpushed commits: 1" "${first_line}"

# Push with tracking, so git adds its in-sync line, which says nothing new either.
git push \
    --quiet \
    --set-upstream \
    "origin" \
    "master" >/dev/null

output="$(render)"
check "clean mark prints alone when in sync with upstream" "${clean_mark}" "${output}"

# Link a worktree, whose listing reports somewhere else and leaves this checkout clean.
git worktree add \
    --quiet \
    "${worktree}"

output="$(render)"
last_line="$(tail -n 1 <<<"${output}")"
check "clean mark closes the output beneath the worktree list" "${clean_mark}" "${last_line}"
first_line="$(head -n 1 <<<"${output}")"
if [[ -z "${first_line}" ]]; then
    check "output opens on the worktree list, not a blank line" "list row" "blank line"
else
    check "output opens on the worktree list, not a blank line" "list row" "list row"
fi
if grep --quiet --fixed-strings -- "$(basename "${worktree}")" <<<"${output}"; then
    check "worktree list prints above the clean mark" "listed" "listed"
else
    check "worktree list prints above the clean mark" "listed" "missing"
fi

if [[ "${failures}" -gt 0 ]]; then
    exit 1
fi
