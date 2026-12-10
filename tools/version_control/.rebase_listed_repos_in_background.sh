#!/usr/bin/env bash
# Keep each listed repo rebased onto its default branch (`rbm`) in the background:
# once per new interactive shell, again whenever the shell enters the repo from outside it,
# and again at the shell's first prompt of each new day.
# Add a repo from the gitignored `extra.sh`:
#   auto_rebase_repos+=("${HOME}/Projects/foo")

auto_rebase_repos+=("${HOME}/.dot-star")

# Skip a repo pulled this recently, so tabs opened together, or a new shell followed by a `cd`, pull once.
auto_rebase_throttle_minutes=5

# Succeed when a directory sits at or below a repo root.
auto_rebase_is_inside() {
    local directory="${1}"
    local root="${2}"

    if [[ "${directory}" == "${root}" ]]; then
        return 0
    elif [[ "${directory}" == "${root}/"* ]]; then
        return 0
    fi
    return 1
}

# Succeed when a run against this repo started within the throttle window.
auto_rebase_is_throttled() {
    local stamp_file="${1}"

    if [[ ! -f "${stamp_file}" ]]; then
        return 1
    elif [[ -n "$(find "${stamp_file}" -mmin "-${auto_rebase_throttle_minutes}" 2>/dev/null)" ]]; then
        return 0
    fi
    return 1
}

# Succeed when git is partway through a rebase in this repo.
auto_rebase_is_rebasing() {
    local repo="${1}"

    local rebase_merge
    rebase_merge="$(git -C "${repo}" rev-parse --path-format=absolute --git-path "rebase-merge")"
    local rebase_apply
    rebase_apply="$(git -C "${repo}" rev-parse --path-format=absolute --git-path "rebase-apply")"

    if [[ -d "${rebase_merge}" ]]; then
        return 0
    elif [[ -d "${rebase_apply}" ]]; then
        return 0
    fi
    return 1
}

# Run `rbm` silently inside the repo, failing fast instead of prompting for a password nobody is there to type.
auto_rebase_run_rbm() {
    local repo="${1}"

    (
        builtin cd "${repo}" || exit 1
        set -o pipefail
        export GIT_TERMINAL_PROMPT=0
        export GIT_SSH_COMMAND="ssh -o BatchMode=yes"
        git_rebase_master >/dev/null 2>&1
    )
}

# Run `rbm` in one repo without a terminal: skip what a person should sort out, abort a conflict and say so.
auto_rebase_repo() {
    local repo="${1}"

    if ! git -C "${repo}" rev-parse --git-dir >/dev/null 2>&1; then
        return 0
    fi

    local stamp_file
    stamp_file="$(git -C "${repo}" rev-parse --path-format=absolute --git-path "auto_rebase_last_run")"
    local tracked_changes
    tracked_changes="$(git -C "${repo}" status --porcelain --untracked-files="no")"

    if auto_rebase_is_throttled "${stamp_file}"; then
        return 0
    elif auto_rebase_is_rebasing "${repo}"; then
        return 0
    elif [[ -n "${tracked_changes}" ]]; then
        return 0
    elif ! git -C "${repo}" symbolic-ref --quiet HEAD >/dev/null; then
        return 0
    fi

    # Stamp before pulling, so a shell starting mid-pull skips instead of racing for git's lock.
    touch "${stamp_file}"

    if auto_rebase_run_rbm "${repo}"; then
        return 0
    elif auto_rebase_is_rebasing "${repo}"; then
        git -C "${repo}" rebase --abort
        echo "auto rbm: conflict rebasing \"${repo}\"; aborted. Run \`rbm\` there to resolve it." >&2
        return 1
    fi

    # Stay quiet on any other failure (offline, no remote): a skipped pull costs nothing.
    return 0
}

# Start `auto_rebase_repo` detached, so neither the prompt waits nor the shell prints job notices.
auto_rebase_in_background() {
    local repo="${1}"

    (auto_rebase_repo "${repo}" &)
}

# Rebase a listed repo whenever the shell lands inside it from outside it, however it got there (`cd`, `pushd`, a jump tool).
auto_rebase_on_prompt() {
    if [[ "${PWD}" == "${auto_rebase_previous_directory}" ]]; then
        return 0
    fi

    local previous_physical_directory="${auto_rebase_previous_physical_directory}"
    local physical_directory
    physical_directory="$(pwd -P)"
    auto_rebase_previous_directory="${PWD}"
    auto_rebase_previous_physical_directory="${physical_directory}"

    # Count the first prompt's directory as already entered; the startup run covered every repo.
    if [[ -z "${previous_physical_directory}" ]]; then
        return 0
    fi

    local root
    for root in "${auto_rebase_roots[@]}"; do
        if ! auto_rebase_is_inside "${physical_directory}" "${root}"; then
            continue
        elif auto_rebase_is_inside "${previous_physical_directory}" "${root}"; then
            continue
        fi
        auto_rebase_in_background "${root}"
    done
}

# Print today's date, so a prompt can tell the day has turned over.
auto_rebase_today() {
    date "+%Y-%m-%d"
}

# Rebase every listed repo at a shell's first prompt of a new day, so a shell left open overnight still pulls.
auto_rebase_on_new_day() {
    local today
    today="$(auto_rebase_today)"
    if [[ "${today}" == "${auto_rebase_last_day}" ]]; then
        return 0
    fi

    auto_rebase_last_day="${today}"
    local root
    for root in "${auto_rebase_roots[@]}"; do
        auto_rebase_in_background "${root}"
    done
}

# Run a function before each prompt, in zsh or bash, without adding it twice.
auto_rebase_add_prompt_hook() {
    local function_name="${1}"

    if [[ -n "${ZSH_VERSION}" ]]; then
        autoload -Uz add-zsh-hook
        add-zsh-hook precmd "${function_name}"
    elif [[ "${PROMPT_COMMAND}" != *"${function_name}"* ]]; then
        PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND%;}; }${function_name}"
    fi
}

auto_rebase_install() {
    # Skip scripts and tool shells that source the rc file, so they never kick off a pull.
    if [[ "$-" != *i* ]]; then
        return 0
    elif [[ ! -t 0 ]]; then
        return 0
    fi

    # Resolve each repo's physical path once, so a symlinked entry (`~/.dot-star`) matches `pwd -P`.
    auto_rebase_roots=()
    local repo
    local root
    for repo in "${auto_rebase_repos[@]}"; do
        root="$(builtin cd "${repo}" 2>/dev/null && pwd -P)"
        if [[ -z "${root}" ]]; then
            continue
        fi
        auto_rebase_roots+=("${root}")
        auto_rebase_in_background "${root}"
    done

    # Count today as covered by the startup run above.
    auto_rebase_last_day="$(auto_rebase_today)"

    auto_rebase_add_prompt_hook "auto_rebase_on_prompt"
    auto_rebase_add_prompt_hook "auto_rebase_on_new_day"
}

auto_rebase_install
unset -f auto_rebase_install
