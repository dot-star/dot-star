# Provide shared helpers for the CLAUDE_*.md supplemental loaders (the
# SessionStart always-on loader and the UserPromptSubmit reference-on-mention
# companion). Source this; do not execute it. Parse the `claude-mention` marker
# and emit additionalContext, warning loudly when the payload nears the cap.

# Mirror the documented 10,000-character cap on hook additionalContext (see
# https://code.claude.com/docs/en/hooks.md#size-limits). Past the cap the
# string is offloaded to a file and replaced with a short preview, silently
# dropping the rest.
CLAUDE_SUPPLEMENTAL_CAP_BYTES=10000

# Warn before the payload breaches the cap above, so the banner (and the
# statusline segment) surfaces while content is still at risk rather than
# already gone.
CLAUDE_SUPPLEMENTAL_WARN_BYTES=9000

# List `claude-mention` keywords one per line for readable diffs:
#     <!-- claude-mention:
#         deploy
#         rollback
#         release
#     -->
# Accept one line too:
#     <!-- claude-mention: deploy, rollback -->
# Drop " # " onward to annotate; "C#" stays a keyword:
#     <!-- claude-mention:
#         # Comment a whole line, or trail one after a keyword.
#         (^|[^[:alnum:]_])ci([^[:alnum:]_]|$)  # match "ci", not "cite"
#     -->

# Echo "<file><tab><keywords>" for each given context file carrying a
# `claude-mention` marker, in argument order, reading them all in one awk pass.
claude_supplemental_mention_keywords() {
    local file
    local readable_files=()

    for file in "$@"; do
        # Skip an unreadable entry (a dangling symlink to a doc not yet created)
        # so one stale link can't abort the `set -e` prompt hook and block every
        # prompt.
        if [ -r "${file}" ]; then
            readable_files+=("${file}")
        fi
    done

    if [ "${#readable_files[@]}" -eq 0 ]; then
        return 0
    fi

    awk '
        function trim(s) {
            gsub(/^[ \t]+|[ \t]+$/, "", s)
            return s
        }
        function emit(s,   t) {
            # Strip a " # " comment to end of line. Require whitespace on both
            # sides of the "#" so a keyword that itself contains one survives:
            # the leading space spares "C#", the trailing one spares "#hashtag",
            # which the surrounding indentation would otherwise make look like
            # a whole-line comment.
            sub(/[ \t]+#[ \t].*/, "", s)
            t = trim(s)
            if (t != "") {
                out = (out == "" ? t : out "," t)
            }
        }
        function flush() {
            if (out != "") {
                print current "\t" out
            }
        }

        # Start each file with fresh state; a block left open never spans files.
        FNR == 1 {
            flush()
            current = FILENAME
            out = ""
            collecting = 0
        }

        # Collect keyword lines until the block closes with "-->".
        collecting {
            if (index($0, "-->") > 0) {
                line = $0
                sub(/-->.*/, "", line)
                emit(line)
                collecting = 0
            } else {
                emit($0)
            }
            next
        }

        # Open a marker; the keywords are inline (single-line) or below (block).
        match($0, /<!--[ \t]*claude-mention:/) {
            rest = substr($0, RSTART)
            sub(/<!--[ \t]*claude-mention:/, "", rest)
            if (index(rest, "-->") > 0) {
                sub(/-->.*/, "", rest)
                emit(rest)
            } else {
                emit(rest)
                collecting = 1
            }
        }

        END { flush() }
    ' "${readable_files[@]}"
}

# Echo the <name> of every SessionStart entry in settings.json that runs this
# loader as `load_claude_md_supplementals.sh <name>`, one per line. Each gets
# its own hook output and size cap; settings.json stays the one list.
claude_supplemental_solo_names() {
    local claude_dir="${CLAUDE_SUPPLEMENTAL_DIR:-${HOME}/.claude}"

    # Treat a missing or malformed settings.json as no solo entries, so a
    # `set -e` caller still loads every file instead of aborting.
    if ! command jq \
        --raw-output \
        '.hooks.SessionStart[]?.hooks[]?.command
            | capture("load_claude_md_supplementals\\.sh +(?<name>[^ ]+)")?
            | .name' \
        "${claude_dir}/settings.json" 2>/dev/null; then
        return 0
    fi
}

# Assemble ~/.claude/CLAUDE_*.md in version-sort order into two globals, taking
# only CLAUDE_<name>.md given a <name>, else all but the solo files. Skip an
# unreadable entry: a dangling link mustn't abort a `set -e` caller.
claude_supplemental_assemble() {
    local name="${1:-}"
    local claude_dir="${CLAUDE_SUPPLEMENTAL_DIR:-${HOME}/.claude}"
    local solo_names
    local file
    local file_name

    solo_names=" $(claude_supplemental_solo_names | tr '\n' ' ') "
    CLAUDE_SUPPLEMENTAL_CONTEXT=""
    CLAUDE_SUPPLEMENTAL_FILES=""
    while IFS= read -r file; do
        if [ ! -r "${file}" ]; then
            continue
        fi

        # Skip a `.meta.md` companion; it holds reasoning for human readers, not rules to load.
        if [[ "${file}" == *.meta.md ]]; then
            continue
        fi

        file_name="${file##*/CLAUDE_}"
        file_name="${file_name%.md}"
        if [ -n "${name}" ] && [ "${file_name}" != "${name}" ]; then
            continue
        elif [ -z "${name}" ] && [[ "${solo_names}" == *" ${file_name} "* ]]; then
            continue
        fi

        CLAUDE_SUPPLEMENTAL_CONTEXT+="===== ${file} ====="$'\n'
        CLAUDE_SUPPLEMENTAL_CONTEXT+="$(cat "${file}")"$'\n\n'
        CLAUDE_SUPPLEMENTAL_FILES+="${file##*/} "
    done < <(ls "${claude_dir}"/CLAUDE_*.md 2>/dev/null |
        sort --version-sort)
    CLAUDE_SUPPLEMENTAL_FILES="${CLAUDE_SUPPLEMENTAL_FILES% }"
}

# Emit <context> as additionalContext for the <event> hook, prepending a loud
# banner that names the at-risk <files> when the payload would breach the cap.
# No-op on empty context.
claude_supplemental_emit() {
    local context="$1"
    local event="$2"
    local files="$3"
    local context_bytes

    if [ -z "${context}" ]; then
        return 0
    fi

    context_bytes=$(printf '%s' "${context}" |
        wc -c |
        awk '{print $1}')
    if [ "${context_bytes}" -gt "${CLAUDE_SUPPLEMENTAL_WARN_BYTES}" ]; then
        local context_kb
        local warn_kb
        local banner
        context_kb=$(awk "BEGIN { printf \"%.1f\", ${context_bytes} / 1024 }")
        warn_kb=$(awk "BEGIN { printf \"%.1f\", ${CLAUDE_SUPPLEMENTAL_WARN_BYTES} / 1024 }")
        banner="⚠️ dot-star supplemental context is ${context_kb}KB, over the ${warn_kb}KB warn threshold. The harness persists oversize hook output and injects only a ~2KB preview, so anything past that is silently dropped from context. Scope or trim these auto-loaded files: ${files}."
        context="${banner}"$'\n\n'"${context}"
    fi

    command jq \
        --null-input \
        --compact-output \
        --arg context "${context}" \
        --arg event "${event}" \
        '{hookSpecificOutput: {hookEventName: $event, additionalContext: $context}}'
}
