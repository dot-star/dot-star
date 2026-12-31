#!/usr/bin/env bash
#
# Stop hook: enforce the bracket-prefix rule for inline-prose alternative
# questions (per ~/.claude/CLAUDE.md, Output > bracket-prefix choice asks).
# Block when the last assistant message contains a ?-terminated sentence
# that offers alternatives (` or `), asks for a go-ahead or pitches a
# commit/land/promote/push follow-up but lacks any `[x]remainder`
# accept-prefix token, and feed the violations back so Claude rewrites the
# question. Block too when an option
# is bracketed but malformed: the remainder placed outside the inline-code
# span renders the `**` literally instead of bolding the option.

set -euo pipefail

input=$(cat)

msg=$(printf '%s' "${input}" |
    command jq --raw-output '.last_assistant_message // empty')
if [ -z "${msg}" ]; then
    exit 0
fi

# Strip fenced code blocks so `or` and quoted bad examples don't trigger.
# Allow an indented fence, since a block nested under a list item is indented.
prose=$(printf '%s\n' "${msg}" |
    sed -E '/^[[:space:]]*```/,/^[[:space:]]*```/d')

# Emit the Stop-hook payload that hands the feedback back to Claude.
block() {
    local reason="$1"

    # Mark the session busy for the page dots; no hook fires when Claude goes back to work.
    printf '%s' "${input}" |
        "$(dirname "${BASH_SOURCE[0]}")/announce_window_state.py" StopBlocked >/dev/null 2>&1 || true
    command jq --null-input --compact-output \
        --arg reason "${reason}" \
        '{decision: "block", reason: $reason}'
}

# Catch a bracket option whose remainder sits outside the code span, rendering
# a literal `**`. Check ahead of the stop_hook_active guard below: the slip
# lands on re-sends, exactly the messages that guard waves through.
broken_span_re='`\[[a-zA-Z0-9-]{1,4}\]`\*\*[a-zA-Z0-9-]'
broken_spans=$(printf '%s\n' "${prose}" |
    grep --extended-regexp "${broken_span_re}" |
    sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//') || true

if [ -n "${broken_spans}" ]; then
    reason=$'Your last message has bracket option(s) whose remainder sits outside the inline-code span, so the `**` renders literally (per ~/.claude/CLAUDE.md Output > bracket-prefix choice asks):\n\n'
    while IFS= read -r broken; do
        reason+="- ${broken}"$'\n'
    done <<<"${broken_spans}"
    reason+=$'\n┌─ 🤖 for Claude ───────────────────────────────────────────────────────'
    reason+=$'\n│ Reply with only the fixed spans, remainder inside the backticks.'
    reason+=$'\n└───────────────────────────────────────────────────────────────────────'

    block "${reason}"
    exit 0
fi

# Skip re-blocking once Claude is already re-running after a Stop block.
stop_hook_active=$(printf '%s' "${input}" |
    command jq --raw-output '.stop_hook_active // false')
if [ "${stop_hook_active}" = "true" ]; then
    exit 0
fi

bracket_re='\[[a-zA-Z]{1,3}\][a-zA-Z]'

# Match a follow-up offer to commit/land/promote/push; these need bracket
# options even when phrased as a bare yes/no question with no ` or `.
offer_re='want me to|should i|shall i'
action_re='commit|land|promote|push'

# Match a lead asking for a go-ahead, whatever the verb.
go_ahead_re='(want me to|should i|shall i)([^a-z]|$)'

# Match a lead that a question word turns into a pick ("Which one should I build").
# Stop at a comma, so a leading clause ("When it passes, should I") stays a go-ahead.
pick_re='(^|[^a-z])(which|what|how|where|when|who|why)[^a-z][^,]*(want me to|should i|shall i)([^a-z]|$)'

violations=()

# Match an inline-code span with the prose on either side of it, for stripping spans one at a time.
code_span_re='^([^`]*)`[^`]*`(.*)$'

# Match a double-quoted span, straight or curly, the same way. Quoted words are
# someone's literal speech (a sample phrase, a cited message), never an ask.
straight_quote_re='^([^"]*)"[^"]*"(.*)$'
curly_quote_re='^(.*)“[^”]*”(.*)$'

# Test whether any question in the text asks for a go-ahead. Expects nocasematch on.
has_go_ahead_question() {
    local rest="$1"
    local question

    while [[ "${rest}" == *"?"* ]]; do
        question="${rest%%\?*}"
        rest="${rest#*\?}"

        # Drop the statements ahead of the question.
        question="${question##*[.!] }"

        # Skip a pick question; a numbered list can answer it.
        if [[ "${question}" =~ ${pick_re} ]]; then
            continue
        elif [[ "${question}" =~ ${go_ahead_re} ]]; then
            return 0
        fi
    done

    return 1
}

# Flag uncovered alternative questions in one blank-line-delimited paragraph.
# Judge brackets per paragraph, not per line: the stem sits above its options,
# so one `[x]remainder` token clears the whole paragraph.
check_paragraph() {
    local para="$1"

    # Match line by line; the bracket pattern can't span a newline, so one test covers the paragraph.
    if [[ "${para}" =~ ${bracket_re} ]]; then
        return
    fi

    local line
    local stripped
    local trimmed
    local is_alternative
    local is_offer

    # Test each line with shell builtins only; a subprocess per line made long replies slow.
    while IFS= read -r line; do
        # Strip inline-code spans so a quoted example like `... or ...?` reads as
        # plain prose with no live question.
        stripped="${line}"
        while [[ "${stripped}" =~ ${code_span_re} ]]; do
            stripped="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
        done

        # Strip quoted spans too, so a quoted phrase like "X or Y?" carries no live question.
        while [[ "${stripped}" =~ ${straight_quote_re} ]]; do
            stripped="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
        done
        while [[ "${stripped}" =~ ${curly_quote_re} ]]; do
            stripped="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
        done

        # Require a live question; every judgment below targets a `?`-bearing line.
        if [[ "${stripped}" != *"?"* ]]; then
            continue
        fi

        is_alternative=false
        if [[ "${stripped}" == *" or "* ]]; then
            is_alternative=true
        fi

        # Pair an offer lead (want me to / should i) with a staging verb so a
        # status question like "Did the commit land?" stays clear of the net.
        is_offer=false
        shopt -s nocasematch
        if [[ "${stripped}" =~ ${offer_re} ]] && [[ "${stripped}" =~ ${action_re} ]]; then
            is_offer=true
        elif has_go_ahead_question "${stripped}"; then
            is_offer=true
        fi
        shopt -u nocasematch

        if [ "${is_alternative}" = false ] && [ "${is_offer}" = false ]; then
            continue
        fi

        trimmed="${line#"${line%%[![:space:]]*}"}"
        trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
        if [ -n "${trimmed}" ]; then
            violations+=("${trimmed}")
        fi
    done <<<"${para}"
}

# Accumulate lines into paragraphs, flushing each at a blank line.
para=""
while IFS= read -r line || [ -n "${line}" ]; do
    if [ -z "${line}" ]; then
        if [ -n "${para}" ]; then
            check_paragraph "${para}"
            para=""
        fi
        continue
    fi
    if [ -z "${para}" ]; then
        para="${line}"
    else
        para+=$'\n'"${line}"
    fi
done <<<"${prose}"
if [ -n "${para}" ]; then
    check_paragraph "${para}"
fi

if [ "${#violations[@]}" -eq 0 ]; then
    exit 0
fi

reason=$'Your last message has question(s) offering alternatives without bracket-prefix accept tokens (per ~/.claude/CLAUDE.md Output > bracket-prefix choice asks):\n\n'
for v in "${violations[@]}"; do
    reason+="- ${v}"$'\n'
done
reason+=$'\n┌─ 🤖 for Claude ───────────────────────────────────────────────────────'
reason+=$'\n│ Reply with only each ask as [x]remainder options, per CLAUDE.md.'
reason+=$'\n└───────────────────────────────────────────────────────────────────────'

block "${reason}"
