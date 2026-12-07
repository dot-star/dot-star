#!/usr/bin/env bash
# Tests for load_claude_md_supplementals_on_prompt.sh.
#
# Builds a throwaway contexts dir whose docs cover each marker shape (inline,
# block, comments, regex terms, blank terms, symlinked, dangling, `.meta.md`),
# feeds the hook UserPromptSubmit payloads and asserts its exact stdout.
#
# Run: bash ai/files/Users/user/.claude/hooks/load_claude_md_supplementals_on_prompt_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="${SCRIPT_DIR}/load_claude_md_supplementals_on_prompt.sh"

passes=0
fails=0

# Resolve the temp dir physically, so it matches the `readlink -f` the hook prints.
tmp="$(cd "$(mktemp -d)" && pwd -P)"
contexts="${tmp}/contexts"
mkdir -p "${contexts}" "${tmp}/real"

# Derive session ids from this run's pid; the hook keys its sentinels on the first 7 characters.
sid_prefix="pt$(printf '%05d' $(($$ % 100000)))"
session_dirs=()

cleanup() {
    rm -rf "${tmp}"
    for dir in "${session_dirs[@]+"${session_dirs[@]}"}"; do
        rm -rf "${dir}"
    done
}
trap cleanup EXIT

# Echo a fresh session id, distinct per call, and remember its sentinel dir for cleanup.
new_session_id() {
    local letter="$1"
    local sid="${sid_prefix:0:6}${letter}"

    rm -rf "/tmp/claude/${sid}"
    session_dirs+=("/tmp/claude/${sid}")
    printf '%s-0000-0000-0000-000000000000' "${sid}"
}

printf '# Deploy guide\n<!-- claude-mention: Deploy, rollback -->\n' >"${contexts}/2-deploy.md"
printf '<!-- claude-mention: zebra -->\n' >"${contexts}/3-notitle.md"
printf '# Blank terms\n<!-- claude-mention: , ,  ,Quokka -->\n' >"${contexts}/4-blank-terms.md"
printf '# No marker\nquokka zebra deploy walrus\n' >"${contexts}/5-nomarker.md"
printf '# Meta\n<!-- claude-mention: deploy -->\n' >"${contexts}/6-skip.meta.md"
printf '# Linked\n<!-- claude-mention: walrus -->\n' >"${tmp}/real/linked-target.md"
ln -s "${tmp}/real/linked-target.md" "${contexts}/7-linked.md"
ln -s "${tmp}/real/missing.md" "${contexts}/8-dangling.md"
printf '# Upper\n<!-- claude-mention: PENGUIN -->\n' >"${contexts}/9-upper.md"
cat >"${contexts}/10-ci.md" <<'EOF'
# CI notes
<!-- claude-mention:
    # Match the bare word.
    (^|[^[:alnum:]_])ci([^[:alnum:]_]|$)  # not "cite"
    C#
-->
EOF
printf '# Not markdown\n<!-- claude-mention: walrus -->\n' >"${contexts}/notes.txt"

# Echo the hook's stdout for a prompt and session id.
run_hook() {
    local prompt="$1"
    local session_id="$2"

    command jq \
        --null-input \
        --compact-output \
        --arg prompt "${prompt}" \
        --arg session_id "${session_id}" \
        '{prompt: $prompt, session_id: $session_id}' |
        CLAUDE_CONTEXTS_DIR="${contexts}" bash "${HOOK}"
}

# Echo the JSON the hook emits for a context string.
expected_output() {
    local context="$1"

    command jq \
        --null-input \
        --compact-output \
        --arg context "${context}" \
        '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $context}}'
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
        printf '  FAIL  %s\n    expected: %s\n    actual:   %s\n' "${label}" "${expected}" "${actual}"
    fi
}

check "empty prompt emits nothing" "" "$(run_hook "" "$(new_session_id a)")"
check "empty session id emits nothing" "" "$(run_hook "deploy" "")"

sid="$(new_session_id b)"
prompt="Please DEPLOY it, cite the zebra, a Penguin, a walrus and a quokka"
context="Relevant context (\"Deploy\" mentioned): read ${contexts}/2-deploy.md (Deploy guide) if useful."$'\n'
context+="Relevant context (\"zebra\" mentioned): read ${contexts}/3-notitle.md () if useful."$'\n'
context+="Relevant context (\"Quokka\" mentioned): read ${contexts}/4-blank-terms.md (Blank terms) if useful."$'\n'
context+="Relevant context (\"walrus\" mentioned): read ${tmp}/real/linked-target.md (Linked) if useful."$'\n'
context+="Relevant context (\"PENGUIN\" mentioned): read ${contexts}/9-upper.md (Upper) if useful."$'\n'
check "matches each doc once, in version-sort order" "$(expected_output "${context}")" "$(run_hook "${prompt}" "${sid}")"
check "repeat prompt in the same session emits nothing" "" "$(run_hook "${prompt}" "${sid}")"

context="Relevant context (\"(^|[^[:alnum:]_])ci([^[:alnum:]_]|$)\" mentioned): read ${contexts}/10-ci.md (CI notes) if useful."$'\n'
check "regex term matches on a later prompt line" "$(expected_output "${context}")" "$(run_hook $'first line\nrun the ci job' "$(new_session_id c)")"
check "regex term skips a longer word" "" "$(run_hook "cite it" "$(new_session_id d)")"

context="Relevant context (\"C#\" mentioned): read ${contexts}/10-ci.md (CI notes) if useful."$'\n'
check "hash inside a keyword survives the comment strip" "$(expected_output "${context}")" "$(run_hook "write some c# code" "$(new_session_id e)")"

context="Relevant context (\"rollback\" mentioned): read ${contexts}/2-deploy.md (Deploy guide) if useful."$'\n'
check "later term in an inline marker matches" "$(expected_output "${context}")" "$(run_hook "roll it back with a ROLLBACK" "$(new_session_id f)")"

echo ""
echo "== Summary: ${passes} passed, ${fails} failed =="

if [ "${fails}" -gt 0 ]; then
    exit 1
fi
