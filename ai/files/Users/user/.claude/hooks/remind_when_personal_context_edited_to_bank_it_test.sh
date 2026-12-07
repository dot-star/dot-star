#!/usr/bin/env bash
# Tests for remind_when_personal_context_edited_to_bank_it.sh.
#
# Links throwaway docs into a throwaway contexts dir (inside a repo, outside
# any repo, behind a target holding glob characters, behind two links) and
# asserts the hook's exact reminder for each edit, or its silence.
#
# Run: bash ai/files/Users/user/.claude/hooks/remind_when_personal_context_edited_to_bank_it_test.sh

set -u

# Drop the repo pointers git hands a hook, or `git -C <scratch> init` reinitializes the real repo as bare.
unset GIT_DIR
unset GIT_INDEX_FILE
unset GIT_PREFIX
unset GIT_WORK_TREE

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/remind_when_personal_context_edited_to_bank_it.sh"

passes=0
fails=0

tmp="$(cd "$(mktemp -d)" && pwd -P)"

# Derive the session ids from the pid, so a parallel run never shares a sentinel dir.
# Lead with the distinct letter, since the hook keeps only the first 7 characters.
session_id="ra$$"
other_session_id="rb$$"
symlink_session_id="rc$$"
sentinel_dirs=(
    "/tmp/claude/${session_id:0:7}"
    "/tmp/claude/${other_session_id:0:7}"
    "/tmp/claude/${symlink_session_id:0:7}"
)
trap 'rm -rf "${tmp}" "${sentinel_dirs[@]}"' EXIT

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

# Run the hook on an edit of <file>, in session <session> under contexts dir <contexts>.
run_hook() {
    local contexts="$1"
    local session="$2"
    local file="$3"

    command jq \
        --null-input \
        --compact-output \
        --arg file "${file}" \
        --arg session "${session}" \
        '{session_id: $session, tool_input: {file_path: $file}}' |
        CLAUDE_CONTEXTS_DIR="${contexts}" bash "${HOOK}"
}

# Echo the reminder the hook prints for <file> reached as <link_name>, in <repo>.
reminder() {
    local file="$1"
    local link_name="$2"
    local repo="$3"
    local context

    context="🔄 Edited a personal context doc: ${file} (reached from dot-star as ${link_name})."
    context+=$'\n'"dot-star ignores the symlink, so the edit only shows in ${repo}'s git status. Commit it there when the change is done and offer that in the follow-up menu."
    command jq \
        --null-input \
        --compact-output \
        --arg context "${context}" \
        '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $context}}'
}

repo="${tmp}/repo"
outside="${tmp}/outside"
contexts="${tmp}/contexts"
mkdir -p "${repo}" "${outside}" "${contexts}"
git -C "${repo}" init --quiet

for name in banked twice; do
    printf '# %s\n' "${name}" >"${repo}/private-${name}.md"
done
printf '# glob\n' >"${repo}/private-[g]lob*?.md"
printf '# g\n' >"${repo}/private-glob.md"
printf '# outside\n' >"${outside}/private-outside.md"
printf '# unlinked\n' >"${repo}/private-unlinked.md"

ln -s "${repo}/private-banked.md" "${contexts}/private-banked.md"
ln -s "${repo}/private-twice.md" "${contexts}/private-twice-b.md"
ln -s "${repo}/private-twice.md" "${contexts}/private-twice-a.md"
ln -s "${repo}/private-glob.md" "${contexts}/private-decoy.md"
ln -s "${repo}/private-[g]lob*?.md" "${contexts}/private-glob.md"
ln -s "${outside}/private-outside.md" "${contexts}/private-outside.md"
ln -s "${repo}/private-unlinked.md" "${contexts}/public-unlinked.md"
printf '# regular\n' >"${contexts}/private-regular.md"

check "missing file path stays silent" "" "$(printf '{}' | CLAUDE_CONTEXTS_DIR="${contexts}" bash "${HOOK}")"
check "edit outside the contexts links stays silent" "" "$(run_hook "${contexts}" "${session_id}" "${tmp}/elsewhere.md")"
check "regular file in the contexts dir stays silent" "" "$(run_hook "${contexts}" "${session_id}" "${contexts}/private-regular.md")"
check "target linked only under another prefix stays silent" "" "$(run_hook "${contexts}" "${session_id}" "${repo}/private-unlinked.md")"
check "missing contexts dir stays silent" "" "$(run_hook "${tmp}/missing" "${session_id}" "${repo}/private-banked.md")"

check "linked doc in a repo names the repo" \
    "$(reminder "${repo}/private-banked.md" "private-banked.md" "${repo}")" \
    "$(run_hook "${contexts}" "${session_id}" "${repo}/private-banked.md")"
check "second edit in the same session stays silent" "" "$(run_hook "${contexts}" "${session_id}" "${repo}/private-banked.md")"
check "edit in another session reminds again" \
    "$(reminder "${repo}/private-banked.md" "private-banked.md" "${repo}")" \
    "$(run_hook "${contexts}" "${other_session_id}" "${repo}/private-banked.md")"
check "doc outside any repo falls back to its own repo" \
    "$(reminder "${outside}/private-outside.md" "private-outside.md" "its own repo")" \
    "$(run_hook "${contexts}" "${session_id}" "${outside}/private-outside.md")"
check "target holding glob characters matches only itself" \
    "$(reminder "${repo}/private-[g]lob*?.md" "private-glob.md" "${repo}")" \
    "$(run_hook "${contexts}" "${session_id}" "${repo}/private-[g]lob*?.md")"
check "doc behind two links names the first in sort order" \
    "$(reminder "${repo}/private-twice.md" "private-twice-a.md" "${repo}")" \
    "$(run_hook "${contexts}" "${session_id}" "${repo}/private-twice.md")"

ln -s "${contexts}" "${tmp}/contexts-link"
check "contexts dir reached through a symlink still matches" \
    "$(reminder "${repo}/private-banked.md" "private-banked.md" "${repo}")" \
    "$(run_hook "${tmp}/contexts-link" "${symlink_session_id}" "${repo}/private-banked.md")"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [ "${fails}" -gt 0 ]; then
    exit 1
fi
