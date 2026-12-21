#!/usr/bin/env bash
# PreToolUse hook: surface the on-demand style guide for the file being written.
# Map the target path to the matching ~/.claude/styles/ guide and inject it as
# context so code lands in the user's style while it is written, not on request.
# Ask for a trim pass on docs loaded into context.
# Silent for paths with no matching guide.
# Keep the payload fields stable: block_rule_breaking_tool_calls.py replays Bash writes through them.

set -u

file_path=""
tool_name=""
session_id=""
{
    IFS= read -r -d '' file_path
    IFS= read -r -d '' tool_name
    IFS= read -r -d '' session_id
} < <(
    command jq \
        --raw-output0 \
        '.tool_input.file_path // "", .tool_name // "", .session_id // ""'
)
if [ -z "${file_path}" ]; then
    exit 0
fi

guides=()
context_docs=()
trim_reminder=""
is_code_edit="false"

# Point at the language-agnostic code rules on any edit that isn't prose.
case "${file_path}" in
*.md | *.txt)
    # Skip prose; CLAUDE.md's Writing style already covers it every session.
    :
    ;;
*.diff | *.patch)
    # Skip diffs; their lines are copied from the files they change, never written in a style.
    :
    ;;
*)
    context_docs+=("code-style.md")
    is_code_edit="true"
    ;;
esac

# Resolve the doc beside this checkout's hook, so a test run reads the copy it ships with.
hook_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
code_style_doc="${hook_dir}/../../../../../contexts/code-style.md"
code_style_read_marker="/tmp/claude/style_guide_reads/${session_id}"

needs_code_style_read() {
    if [ "${is_code_edit}" != "true" ]; then
        return 1
    elif [ -z "${session_id}" ]; then
        return 1
    elif [[ "${session_id}" == *"/"* ]]; then
        return 1
    elif [[ "${file_path##*/}" != *"."* ]]; then
        # Skip extensionless state files other hooks read (objective, prune marks).
        return 1
    elif [ -e "${code_style_read_marker}" ]; then
        return 1
    elif [ ! -r "${code_style_doc}" ]; then
        return 1
    fi
    return 0
}

# Block the session's first code edit once, inlining code-style.md: a bare pointer gets skipped.
# Write the marker first so a failed write never blocks every edit.
if needs_code_style_read &&
    mkdir -p "${code_style_read_marker%/*}" &&
    touch "${code_style_read_marker}"; then
    block_reason="Redo this edit to ${file_path} once you've applied the code rules below."
    block_reason+=$'\n'"Only this session's first code edit is blocked; later edits go through."
    block_reason+=$'\n\n'"$(cat "${code_style_doc}")"
    command jq \
        --null-input \
        --compact-output \
        --arg reason "${block_reason}" \
        '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
    exit 0
fi

# Point at the banking rules on a todo file, where banked entries get written.
case "${file_path}" in
todo.md | */todo.md | TODO.md | */TODO.md)
    context_docs+=("todo-banking.md")
    ;;
esac

# Ask for a trim pass on docs loaded into context, where every word costs every session.
case "${file_path}" in
CLAUDE.md | */CLAUDE.md | */CLAUDE.user.md | */CLAUDE_*.md | */ai/contexts/*.md | */.claude/projects/*/memory/*.md | */skills/*/SKILL.md)
    trim_reminder="After this edit lands, re-read what it added to ${file_path} and trim it: cut every word whose loss keeps the meaning. Keep a reason or edge case only when a reader with the instruction alone would break or misapply it."
    ;;
esac

# Map by content type so the right guide is in context as the code is written.
case "${file_path}" in
*.py)
    guides+=("python-docstring-style.md")
    guides+=("python-style.md")
    guides+=("python-typing-style.md")
    ;;
*.sh | *.bash | *.zsh | *.bashrc | *.zshrc | *.bash_profile | *.zprofile)
    guides+=("shell-style.md")
    ;;
esac

# Add the test guide on test files, on top of the docstring guide above.
case "${file_path}" in
*_test.py | */test_*.py)
    guides+=("python-test-style.md")
    ;;
esac

# Nudge the naming guide on Write; creating a file is when the name matters.
if [ "${tool_name}" = "Write" ]; then
    guides+=("file-naming-style.md")
fi

if [ "${#guides[@]}" -eq 0 ] && [ "${#context_docs[@]}" -eq 0 ] && [ -z "${trim_reminder}" ]; then
    exit 0
fi

reminder=""

if [ "${#guides[@]}" -gt 0 ] || [ "${#context_docs[@]}" -gt 0 ]; then
    reminder="Apply the user's style guide(s) to ${file_path} as you write it; read each now if not already read this session:"
fi

# Guard each loop; bash 3.2 under `set -u` treats an empty array as unbound.
if [ "${#context_docs[@]}" -gt 0 ]; then
    for context_doc in "${context_docs[@]}"; do
        reminder+=" ~/.dot-star/ai/contexts/${context_doc}"
    done
fi

if [ "${#guides[@]}" -gt 0 ]; then
    for guide in "${guides[@]}"; do
        reminder+=" ~/.claude/styles/${guide}"
    done
fi

if [ -n "${trim_reminder}" ] && [ -n "${reminder}" ]; then
    reminder+=" ${trim_reminder}"
elif [ -n "${trim_reminder}" ]; then
    reminder="${trim_reminder}"
fi

command jq --null-input --compact-output \
    --arg ctx "${reminder}" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $ctx}}'
