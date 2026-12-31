#!/usr/bin/env bash
#
# statusLine hook: prints adjacent bracketed segments of the form
#   [<context-size>][<supplemental-size>][<worktree-name> or NWT][<title> • <objective>][<tty> <short-session-id>]
# Each bracket is optional. The title/objective bracket renders whichever of
# title / objective is present; both together are joined with " • ". The bullet
# never appears in a title or summary, so it can't be misread as their content
# the way a hyphen can.
#
# Sources:
#   - tty:       terminal the session runs on (e.g. ttys003), the handle to say or
#                paste; macOS reuses it once the tab closes, so the id rides along
#   - short-session-id: name of the session-scoped dir /tmp/claude/<sid>, so the bar
#                matches a Finder window open on that dir
#   - context:   prompt tokens of the last main-chain assistant turn in the
#                transcript, flagged ⚠️ past CONTEXT_WARN_TOKENS, 🚨 past
#                CONTEXT_ALERT_TOKENS and ‼️ past CONTEXT_CRITICAL_TOKENS
#   - supplemental: byte size of the always-on ~/.claude/CLAUDE_*.md payload,
#                shown only past the loader's warn threshold (⚠️md<kb>k/<cap>k,
#                🚨 once the harness cap silently truncates it)
#   - worktree:  session-scoped marker (record_worktree_for_statusline.sh), else cwd inspection;
#                NWT (no worktree) when the cwd is a main checkout
#   - title:     most recent {"type":"custom-title", ...} in the transcript
#                (written by /rename)
#   - objective: session-scoped marker /tmp/claude/<sid>/objective when present
#                (caveman summary written by the assistant on the first user
#                message), else the first plain user prompt in the transcript
#
# The whole bar sits on the session's own background color when color_tab_per_session.py
# ran in "stripe" mode; without that file the bar renders on the terminal's.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/claude_session_dir.inc.sh"
source "$(dirname -- "${BASH_SOURCE[0]}")/exit_session.inc.sh"
source "$(dirname -- "${BASH_SOURCE[0]}")/load_claude_md_supplementals.inc.sh"
source "$(dirname -- "${BASH_SOURCE[0]}")/print_process_tty.inc.sh"

cyan=$'\033[36m'
yellow=$'\033[33m'
bold_red=$'\033[1;31m'
bold_magenta=$'\033[1;35m'
reset=$'\033[0m'

# Drop these words from a summary before capping it: articles, pronouns and
# auxiliary verbs spend characters without adding signal at a glance. Mirrors the
# caveman style the objective marker is written in.
FILLER_WORDS="a am an are be been being can could did do does had has have he"
FILLER_WORDS+=" her hers him his i is it its may me might mine must my our ours"
FILLER_WORDS+=" shall she should that the their theirs them these they this"
FILLER_WORDS+=" those us was we were will would you your yours"

OBJECTIVE_MAX_CHARS=60
OBJECTIVE_MAX_WORDS=6

# Cap the title tighter than the objective. Both share one bracket, so a
# sentence-length /rename title otherwise pushes the bar past the terminal edge.
TITLE_MAX_CHARS=40
TITLE_MAX_WORDS=5

# Warn (⚠️) past this many context tokens, then escalate to alert (🚨) and
# critical (‼️) at the higher marks, tracking where model quality falls off:
#   - The Sweet Spot (150k – 170k): recall and reasoning stay sharp.
#   - The Warning Zone (250k – 350k): reasoning noticeably declines.
#   - The Ceiling (400k): the model gets fuzzy and loses the thread.
# Render by tier:
#   [163k]          sweet spot
#   [⚠️181k/400k]    past the sweet spot
#   [🚨267k/400k]    warning zone
#   [‼️412k/400k]    ceiling
CONTEXT_WARN_TOKENS=170000
CONTEXT_ALERT_TOKENS=250000
CONTEXT_CRITICAL_TOKENS=400000

# Scan this much of the transcript's end for the context size: enough for the
# last assistant turn and its tool results in nearly every case, while a redraw
# stays cheap.
CONTEXT_SCAN_BYTES=262144

flatten() {
    local s="$1"
    s="${s//$'\n'/ }"
    s="${s//$'\r'/ }"
    printf '%s' "${s}"
}

drop_filler_words() {
    local s="$1"

    # Return early on an empty summary; expanding an empty array trips set -u on
    # the bash 3.2 that ships with macOS.
    if [ -z "${s}" ]; then
        printf '%s' "${s}"
        return
    fi

    local words
    read -r -a words <<<"${s}"

    local kept=""
    local word
    shopt -s nocasematch
    for word in "${words[@]}"; do
        if [[ " ${FILLER_WORDS} " == *" ${word} "* ]]; then
            continue
        fi
        kept="${kept:+${kept} }${word}"
    done
    shopt -u nocasematch

    # Keep the original when every word was filler, so an all-filler summary
    # still renders something.
    if [ -z "${kept}" ]; then
        printf '%s' "${s}"
    else
        printf '%s' "${kept}"
    fi
}

shrink() {
    local s
    s="$(flatten "$1")"
    s="$(drop_filler_words "${s}")"
    local max_chars="$2"
    local max_words="$3"

    local words
    read -r -a words <<<"${s}"
    local original_count="${#words[@]}"

    # Drop whole trailing words until within the word cap and within the char
    # cap (reserving three chars for the ellipsis appended below).
    while [ "${#words[@]}" -gt "${max_words}" ] ||
        { [ "${#words[@]}" -gt 1 ] && [ "${#s}" -gt "$((max_chars - 3))" ]; }; do
        unset 'words[$((${#words[@]} - 1))]'
        s="${words[*]}"
    done

    if [ "${#words[@]}" -lt "${original_count}" ]; then
        # Words were dropped; signal the truncation.
        s="${s}..."
    elif [ "${#s}" -gt "${max_chars}" ]; then
        # A single word still overflows the char cap; hard-cut it.
        s="${s:0:max_chars-3}..."
    fi

    printf '%s' "${s}"
}

# Read every input field in one jq call, since the bar redraws often. Keep the
# fields empty when the input won't parse, so the bar still renders what it can.
session_id=""
cwd=""
transcript=""
{
    IFS= read -r -d '' session_id
    IFS= read -r -d '' cwd
    IFS= read -r -d '' transcript
} < <(
    command jq \
        --raw-output0 \
        '.session_id // "", .cwd // .workspace.current_dir // "", .transcript_path // ""' \
        2>/dev/null
) || true

worktree_name=""
gitdir=""

sid_dir=$(claude_session_dir "${session_id}")
marker="${sid_dir}/worktree"
if [ -n "${sid_dir}" ] && [ -f "${marker}" ]; then
    path=$(head -n 1 "${marker}")
    if [ -d "${path}" ]; then
        worktree_name="${path##*/}"
    fi
fi

if [ -z "${worktree_name}" ]; then
    if [ -n "${cwd}" ]; then
        gitdir=$(cd "${cwd}" 2>/dev/null && git rev-parse --absolute-git-dir 2>/dev/null || true)
        case "${gitdir}" in
        */worktrees/*)
            worktree_name="${gitdir##*/worktrees/}"
            worktree_name="${worktree_name%%/*}"
            ;;
        esac
    fi
fi

# Pick up the session's stripe color, written by color_tab_per_session.py at SessionStart.
session_bg=""
color_marker="${sid_dir}/color.json"
if [ -n "${sid_dir}" ] && [ -f "${color_marker}" ]; then
    stripe=$(command jq --raw-output '.stripe // empty' "${color_marker}" 2>/dev/null || true)
    if [ -n "${stripe}" ]; then
        session_bg=$'\033[48;2;'"${stripe}"'m'

        # Re-arm the background after every color reset, so the segment colors
        # below switch the foreground without punching holes in the stripe.
        reset="${reset}${session_bg}"
    fi
fi

title=""
objective=""

obj_marker="${sid_dir}/objective"
if [ -n "${sid_dir}" ] && [ -f "${obj_marker}" ]; then
    objective=$(head -n 1 "${obj_marker}")
fi

if [ -n "${transcript}" ] && [ -f "${transcript}" ]; then
    title=$(grep --fixed-strings '"type":"custom-title"' "${transcript}" |
        tail -n 1 |
        command jq --raw-output '.customTitle // empty' \
            2>/dev/null || true)

    if [ -z "${objective}" ]; then
        # First plain user prompt: skip sub-agent turns, tool results (array
        # content), and slash-command / system-tag messages.
        objective=$(grep --fixed-strings '"type":"user"' "${transcript}" |
            head -n 30 |
            command jq --raw-output 'select(.isSidechain == false
                                              and (.message.content | type) == "string"
                                              and (.message.content | startswith("<") | not)
                                              and (.message.content | startswith("/") | not))
                                       | .message.content' \
                2>/dev/null |
            head -n 1 ||
            true)
    fi
fi

title=$(shrink "${title}" "${TITLE_MAX_CHARS}" "${TITLE_MAX_WORDS}")
objective=$(shrink "${objective}" "${OBJECTIVE_MAX_CHARS}" "${OBJECTIVE_MAX_WORDS}")
if [ -n "${title}" ] && [ "${title}" = "${objective}" ]; then
    objective=""
fi

# Print the prompt tokens (input + cache creation + cache read) of the newest
# main-chain assistant turn on stdin, reading lines newest first.
newest_prompt_tokens() {
    local reverse=(tac)
    if ! command -v tac >/dev/null; then
        reverse=(tail -r)
    fi

    "${reverse[@]}" |
        command jq --raw-output 'select(.isSidechain == false and .message.usage != null)
                                   | .message.usage
                                   | (.input_tokens // 0)
                                       + (.cache_creation_input_tokens // 0)
                                       + (.cache_read_input_tokens // 0)' \
            2>/dev/null |
        head -n 1
}

# Read the context size from the transcript's end only, since the bar redraws
# often and the file grows to megabytes. Fall back to the whole file when the
# end holds no assistant turn.
context_tokens=""
if [ -n "${transcript}" ] && [ -f "${transcript}" ]; then
    # Use -c, since BSD tail has no --bytes.
    context_tokens=$(tail -c "${CONTEXT_SCAN_BYTES}" "${transcript}" | newest_prompt_tokens || true)
    if [ -z "${context_tokens}" ]; then
        context_tokens=$(newest_prompt_tokens <"${transcript}" || true)
    fi
fi

# Format the context size, bare until it needs attention: below the warn mark it
# shows just the count in the bar's own gray, then escalates to a ⚠️, 🚨 and ‼️
# budget against the critical ceiling.
context_segment=""
if [ -n "${context_tokens}" ] && [ "${context_tokens}" -gt 0 ] 2>/dev/null; then
    context_k=$((context_tokens / 1000))
    context_limit="/$((CONTEXT_CRITICAL_TOKENS / 1000))k"
    if [ "${context_tokens}" -ge "${CONTEXT_CRITICAL_TOKENS}" ]; then
        context_color="${bold_magenta}"
        context_reset="${reset}"
        context_marker="‼️"
    elif [ "${context_tokens}" -ge "${CONTEXT_ALERT_TOKENS}" ]; then
        context_color="${bold_red}"
        context_reset="${reset}"
        context_marker="🚨"
    elif [ "${context_tokens}" -ge "${CONTEXT_WARN_TOKENS}" ]; then
        context_color="${yellow}"
        context_reset="${reset}"
        context_marker="⚠️"
    else
        context_color=""
        context_reset=""
        context_marker=""
        context_limit=""
    fi
    context_segment="[${context_color}${context_marker}${context_k}k${context_limit}${context_reset}]"
fi

# Flag the largest CLAUDE_*.md hook output once it crosses the loader's warn
# threshold, escalating past the harness cap where content is silently
# truncated. Measure each output alone, since each has its own cap.
supplemental_segment=""
supplemental_bytes=0
while IFS= read -r supplemental_name; do
    claude_supplemental_assemble "${supplemental_name}"
    payload_bytes=$(printf '%s' "${CLAUDE_SUPPLEMENTAL_CONTEXT}" |
        wc -c |
        awk '{print $1}')
    if [ "${payload_bytes}" -gt "${supplemental_bytes}" ]; then
        supplemental_bytes="${payload_bytes}"
    fi
done < <(
    echo ""
    claude_supplemental_solo_names
)

if [ "${supplemental_bytes}" -gt "${CLAUDE_SUPPLEMENTAL_WARN_BYTES}" ]; then
    supplemental_kb=$(awk "BEGIN { printf \"%.1f\", ${supplemental_bytes} / 1024 }")
    supplemental_cap_kb=$(awk "BEGIN { printf \"%.1f\", ${CLAUDE_SUPPLEMENTAL_CAP_BYTES} / 1024 }")
    if [ "${supplemental_bytes}" -gt "${CLAUDE_SUPPLEMENTAL_CAP_BYTES}" ]; then
        supplemental_segment="[${bold_red}🚨md${supplemental_kb}k/${supplemental_cap_kb}k${reset}]"
    else
        supplemental_segment="[${yellow}⚠️md${supplemental_kb}k/${supplemental_cap_kb}k${reset}]"
    fi
fi

# Lead with the terminal name, the part copied most.
session_label=""
claude_pid=$(find_claude_pid || true)
if [ -n "${claude_pid}" ]; then
    session_label=$(print_process_tty "${claude_pid}")
fi

# Show the session dir's own name rather than re-abbreviating the id, so the bar
# always matches the folder claude_session_dir created.
if [ -n "${sid_dir}" ]; then
    session_label="${session_label:+${session_label} }${sid_dir##*/}"
fi

session_segment=""
if [ -n "${session_label}" ]; then
    session_segment="[${session_label}]"
fi

out="${context_segment}${supplemental_segment}"
if [ -n "${worktree_name}" ]; then
    out+="[${cyan}${worktree_name}${reset}]"
elif [ -n "${gitdir}" ]; then
    # Mark a session working in a main checkout, so the slot always says where
    # the work happens. Skip it outside a repo, where no worktree could exist.
    out+="[${cyan}NWT${reset}]"
fi

if [ -n "${title}" ] && [ -n "${objective}" ]; then
    out+="[${title} • ${objective}]"
elif [ -n "${title}" ]; then
    out+="[${title}]"
elif [ -n "${objective}" ]; then
    out+="[${objective}]"
fi

# Trail with the session's handles: they're looked up least often of the segments.
out+="${session_segment}"

if [ -n "${out}" ]; then
    printf '%s%s%s\n' "${session_bg}" "${out}" $'\033[0m'
fi
