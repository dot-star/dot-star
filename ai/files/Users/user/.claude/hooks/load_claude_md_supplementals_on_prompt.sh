#!/usr/bin/env bash
#
# UserPromptSubmit hook: when a prompt mentions a context doc's
# `claude-mention` keyword, inject a one-line reference pointing at the full
# doc in ai/contexts/ (not its content), once per session. The full doc loads
# in its own repo via CLAUDE.local.md @import; this just surfaces a pointer so
# Claude can read it on demand from anywhere.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/load_claude_md_supplementals.inc.sh"
source "$(dirname -- "${BASH_SOURCE[0]}")/claude_session_dir.inc.sh"

# Read every field in one jq call, since the hook runs on every prompt. Split
# on NUL so a multi-line prompt survives.
{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' session_id
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // ""'
)

if [ -z "${prompt}" ]; then
    exit 0
fi

sentinel_dir=$(claude_session_dir "${session_id}")
if [ -z "${sentinel_dir}" ]; then
    exit 0
fi

contexts_dir="${CLAUDE_CONTEXTS_DIR:-${HOME}/.dot-star/ai/contexts}"
mkdir -p "${sentinel_dir}"

# Lowercase the prompt once for case-insensitive keyword matching.
prompt_lower=$(printf '%s' "${prompt}" | tr '[:upper:]' '[:lower:]')

# Gather the docs not yet referenced this session, in version-sort order.
candidate_files=()
while IFS= read -r file; do
    # Skip a `.meta.md` companion; a marker quoted in its reasoning isn't a mention target.
    if [[ "${file}" == *".meta.md" ]]; then
        continue
    fi

    sentinel="${sentinel_dir}/referenced-${file##*/}"
    if [ -e "${sentinel}" ]; then
        continue
    fi
    candidate_files+=("${file}")
done < <(ls "${contexts_dir}"/*.md 2>/dev/null | sort --version-sort)

if [ "${#candidate_files[@]}" -eq 0 ]; then
    exit 0
fi

# Read every candidate's keywords in one pass, since the hook runs on every prompt.
marked_files=()
keywords=()
while IFS=$'\t' read -r file keyword; do
    marked_files+=("${file}")
    keywords+=("${keyword}")
done < <(claude_supplemental_mention_keywords "${candidate_files[@]}")

if [ "${#marked_files[@]}" -eq 0 ]; then
    exit 0
fi

# Lowercase every keyword string in one call; tr maps character for character, so commas stay aligned.
keywords_lower=()
while IFS= read -r keyword_lower; do
    keywords_lower+=("${keyword_lower}")
done < <(printf '%s\n' "${keywords[@]}" | tr '[:upper:]' '[:lower:]')

# Emit a pointer for each not-yet-referenced doc whose keyword the prompt
# mentions, and mark it so later prompts in the session don't repeat it.
context=""
referenced_files=""
for index in "${!marked_files[@]}"; do
    file="${marked_files[${index}]}"
    sentinel="${sentinel_dir}/referenced-${file##*/}"

    # Match the prompt against any one of the marker's comma-separated keywords,
    # each an extended-regex pattern (case-insensitive). A plain word still works
    # as a literal substring; metacharacters are active, so author boundaries
    # portably: prefer (^|[^[:alnum:]_])word([^[:alnum:]_]|$) over \b (GNU-only)
    # or [[:<:]] (BSD-only), since dot-star runs on both macOS and Ubuntu.
    matched=""
    IFS=',' read -ra keyword_terms <<<"${keywords[${index}]}"
    IFS=',' read -ra keyword_terms_lower <<<"${keywords_lower[${index}]}"
    for term_index in "${!keyword_terms[@]}"; do
        # Trim surrounding whitespace from both spellings of the term.
        term="${keyword_terms[${term_index}]}"
        term="${term#"${term%%[![:space:]]*}"}"
        term="${term%"${term##*[![:space:]]}"}"
        term_lower="${keyword_terms_lower[${term_index}]}"
        term_lower="${term_lower#"${term_lower%%[![:space:]]*}"}"
        term_lower="${term_lower%"${term_lower##*[![:space:]]}"}"

        # Leave term_lower unquoted so its metacharacters act as regex, not literals.
        if [ -n "${term_lower}" ] && [[ "${prompt_lower}" =~ ${term_lower} ]]; then
            matched="${term}"
            break
        fi
    done

    if [ -z "${matched}" ]; then
        continue
    fi

    # Resolve the symlink so the pointer names the real file. Some context docs
    # symlink into another repo, and Edit/Write refuse to write through a
    # symlink, so a pointer at the link path can be read but never edited.
    target=$(readlink -f "${file}")

    title=$(sed -n 's/^# *//p' "${file}" | head -n 1)
    context+="Relevant context (\"${matched}\" mentioned): read ${target} (${title}) if useful."$'\n'
    referenced_files+="${file##*/} "
    touch "${sentinel}"
done

claude_supplemental_emit "${context}" "UserPromptSubmit" "${referenced_files% }"
