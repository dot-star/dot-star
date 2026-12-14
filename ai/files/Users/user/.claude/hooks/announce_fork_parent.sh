#!/usr/bin/env bash
#
# SessionStart hook: tell a session opened by fork_session_on_prompt.sh
# which session it forked from and where that transcript lives. Fires on a
# fresh start only; a `/clear` or resume inside the fork inherits the same
# environment and would otherwise announce the parent again.

set -euo pipefail

# Set how many parent turns (a prompt plus its replies) the fork gets quoted.
# Cover a `miss` (slip, correction, turn between) and the last menu a bracket letter answers.
recent_turn_count=3

# Match Claude Code's cap on a hook's additionalContext; past it the context is swapped for a short preview.
context_limit=10000

# Leave room under the cap for the JSON escaping of quotes and newlines in the excerpt.
context_headroom=500

# Echo the transcript's text from its last `recent_turn_count` user prompts on, tool calls and thinking left out.
recent_turns() {
    local transcript="${1}"

    command jq \
        --slurp \
        --raw-output \
        --argjson turns "${recent_turn_count}" \
        '
        def text_of:
            if type == "string" then . else map(select(.type == "text").text) | join("\n") end;
        [
            .[]
            | select(.type == "user" or .type == "assistant")
            | select((.isMeta | not) and (.isSidechain | not))
            | {role: .type, text: (.message.content | text_of)}
            | select(.text != "")
        ]
        | (map(.role) | indices("user")) as $prompts
        | .[($prompts[-$turns] // 0):]
        | map((if .role == "user" then "USER" else "CLAUDE" end) + ": " + .text)
        | join("\n\n")
        ' \
        "${transcript}"
}

# Append the parent's last turns to the context, so a short reference to them needs no transcript read.
# Keep the excerpt's tail when it runs long, since the last reply matters most.
quote_recent_turns() {
    local excerpt
    local heading
    local excerpt_budget

    if [ ! -f "${CLAUDE_FORKED_TRANSCRIPT:-}" ]; then
        return 0
    elif ! excerpt=$(recent_turns "${CLAUDE_FORKED_TRANSCRIPT}"); then
        return 0
    elif [ -z "${excerpt}" ]; then
        return 0
    fi

    heading=$'\n\n'"The parent session's last ${recent_turn_count} turns, as of the fork (tool calls left out); read the transcript only for what they don't show:"$'\n\n'
    excerpt_budget=$((context_limit - ${#context} - ${#heading} - context_headroom))
    if [ "${#excerpt}" -gt "${excerpt_budget}" ]; then
        excerpt="[earlier part trimmed] ${excerpt: -${excerpt_budget}}"
    fi

    context+="${heading}${excerpt}"
}

input=$(cat)
source_event=$(command jq --raw-output '.source // empty' <<<"${input}")

if [ -z "${CLAUDE_FORKED_FROM:-}" ] || [ "${source_event}" != "startup" ]; then
    exit 0
fi

context="This session was forked from session ${CLAUDE_FORKED_FROM} to take on a side task while that session carries on."
context+=" Its transcript is at ${CLAUDE_FORKED_TRANSCRIPT:-an unknown path} (JSONL, one event per line)."
context+=" Read it only as far as the task needs: the user's references to earlier work (that file, the bug we found) point there."
if [ -n "${CLAUDE_FORKED_FROM_ADDRESS:-}" ]; then
    context+=" Reach that session with SendMessage to ${CLAUDE_FORKED_FROM_ADDRESS}, e.g. to report back when the task is done."
fi

quote_recent_turns

command jq \
    --null-input \
    --compact-output \
    --arg context "${context}" \
    '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $context}}'
