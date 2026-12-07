#!/usr/bin/env bash
#
# SessionStart hook: warn when a personal context doc isn't banked in its own
# repo. ai/contexts/private-* are gitignored symlinks, so a dangling link, an
# untracked target, or an edited target never shows in this repo's
# `git status` and is easy to lose. Check the other direction too: a
# private-*.md sitting beside the linked targets with no link of its own is
# banked but never reaches dot-star. Print the report on stdout and exit 0, so
# it lands in the session's context and Claude raises it; stay silent when
# every link resolves to a tracked, clean file and every source doc is linked.

set -euo pipefail

contexts_dir="${CLAUDE_CONTEXTS_DIR:-${HOME}/.dot-star/ai/contexts}"

# Hold each path set as newline-wrapped entries, since bash 3.2 has no associative arrays.
repo_dirs=$'\n'
tracked_paths=$'\n'
dirty_paths=$'\n'

# Record one target directory's git state with one call per question, never one per link.
record_git_state() {
    local dir="$1"
    local rev_parse_output
    local prefix=""
    local index
    local path
    local entry
    local skip_next=false
    local names=()
    local tracked_names=()

    if ! rev_parse_output="$(git -C "${dir}" rev-parse --is-inside-work-tree --show-prefix 2>/dev/null)"; then
        return 0
    fi

    repo_dirs+="${dir}"$'\n'

    # Read the prefix off the second line; at the repo root it is blank, so the substitution drops it.
    if [[ "${rev_parse_output}" == *$'\n'* ]]; then
        prefix="${rev_parse_output#*$'\n'}"
    fi

    # Name each target in this directory relative to it, the way ls-files prints them back.
    for index in "${!link_target_dirs[@]}"; do
        if [ "${link_target_dirs[${index}]}" = "${dir}" ]; then
            names+=("${link_targets[${index}]##*/}")
        fi
    done

    # Count a directory target as tracked when anything under it is, as `ls-files --error-unmatch` does.
    while IFS= read -r -d '' path; do
        tracked_paths+="${dir}/${path%%/*}"$'\n'
        tracked_names+=("${path%%/*}")
    done < <(git -C "${dir}" ls-files -z -- "${names[@]}" 2>/dev/null)

    if [ "${#tracked_names[@]}" -eq 0 ]; then
        return 0
    fi

    # Map each status entry back to its target; porcelain paths are relative to the repo root.
    while IFS= read -r -d '' entry; do
        if [ "${skip_next}" = true ]; then
            # Skip the source path a rename or copy entry carries after its own.
            skip_next=false
            continue
        fi

        if [[ "${entry:0:2}" == *[RC]* ]]; then
            skip_next=true
        fi
        path="${entry:3}"
        path="${path#"${prefix}"}"
        dirty_paths+="${dir}/${path%%/*}"$'\n'
    done < <(git -C "${dir}" status --porcelain -z -- "${tracked_names[@]}" 2>/dev/null)
}

# Append one link's problem to the report, or nothing when it is banked and clean.
report_link_problem() {
    local link="$1"
    local target="$2"
    local dir="$3"
    local key="${dir}/${target##*/}"

    if [ -z "${target}" ]; then
        # Skip a regular file; it is tracked or ignored by this repo's own rules.
        return 0
    elif [ ! -e "${target}" ]; then
        report+="dangling: ${link} -> ${target}"$'\n'
    elif [[ "${repo_dirs}" != *$'\n'"${dir}"$'\n'* ]]; then
        report+="outside any git repo: ${target}"$'\n'
    elif [[ "${tracked_paths}" != *$'\n'"${key}"$'\n'* ]]; then
        report+="untracked: ${target}"$'\n'
    elif [[ "${dirty_paths}" == *$'\n'"${key}"$'\n'* ]]; then
        report+="uncommitted edits: ${target}"$'\n'
    fi
}

# Append "unlinked: <doc>" for each private-*.md in a source directory that no
# link in the contexts dir resolves to, skipping .meta.md companions.
report_unlinked_source_docs() {
    local source_dir
    local doc

    while IFS= read -r source_dir; do
        if [ -z "${source_dir}" ]; then
            continue
        fi

        for doc in "${source_dir}"/private-*.md; do
            if [ ! -e "${doc}" ]; then
                # Skip the literal glob when the directory holds no private-*.md.
                continue
            elif [[ "${doc}" == *".meta.md" ]]; then
                # Skip a .meta.md companion; it explains its doc to humans and never loads as context.
                continue
            elif [[ $'\n'"${linked_targets}" != *$'\n'"${doc}"$'\n'* ]]; then
                report+="unlinked: ${doc} (ln -s '${doc}' '${contexts_dir}/${doc##*/}')"$'\n'
            fi
        done
    done < <(printf '%s\n' "${link_target_dirs[@]}" | sort --unique)
}

# Read each link once, keeping links, their targets and the resolving targets' dirs index-aligned.
links=()
link_targets=()
for link in "${contexts_dir}"/private-*; do
    if [ ! -e "${link}" ] && [ ! -L "${link}" ]; then
        # Skip the literal glob when the directory holds no private-* entries.
        continue
    fi

    links+=("${link}")
    link_targets+=("$(readlink -- "${link}" || true)")
done

# Remember where the resolving links point, so the reverse check knows
# which directories hold the source docs.
linked_targets=""
resolving_indexes=()
resolving_targets=()
for index in "${!link_targets[@]}"; do
    target="${link_targets[${index}]}"
    if [ -n "${target}" ] && [ -e "${target}" ]; then
        resolving_indexes+=("${index}")
        resolving_targets+=("${target}")
        linked_targets+="${target}"$'\n'
    fi
done

report=""
link_target_dirs=()
if [ "${#resolving_targets[@]}" -gt 0 ]; then
    # Find every resolving target's directory in one call; dirname takes many operands.
    position=0
    while IFS= read -r dir; do
        link_target_dirs[${resolving_indexes[${position}]}]="${dir}"
        position=$((position + 1))
    done < <(dirname -- "${resolving_targets[@]}")

    while IFS= read -r dir; do
        record_git_state "${dir}"
    done < <(printf '%s\n' "${link_target_dirs[@]}" | sort --unique)
fi

for index in "${!links[@]}"; do
    report_link_problem "${links[${index}]}" "${link_targets[${index}]}" "${link_target_dirs[${index}]:-}"
done

if [ -n "${linked_targets}" ]; then
    report_unlinked_source_docs
fi

if [ -z "${report}" ]; then
    exit 0
fi

printf '🔴 Personal context docs not banked in their repo or not linked into dot-star (it ignores the symlinks, so only that repo shows them):\n%s' "${report}"
