# Version Control Aliases

alias a.="git add ."
alias abort="git rebase --abort"
alias add.="git add ."
alias add="rc_add"
alias addp.="git add --patch ."
alias addp="git add --patch"
alias addu.="git add --update ."
alias addu="git add --update"
alias adu="git add --update"
alias am="amend"
alias amend="git commit --amend --date=now"
alias ap.="git add --patch ."
alias ap="git add --patch"
alias apply="git_stash_apply"
alias au.="git add --update ."
alias au="git add --update"
alias br="rc_branch"
alias branch="rc_branch"
alias branches="rc_branches"
alias brs="rc_branches"

commit_bump() {
    # $ bump
    # >> git commit -m "Bump"
    # $ bump the thing
    # >> git commit -m "Bump the thing"
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="Bump"
    else
        message="Bump ${thing}"
    fi

    rc_commit "${message}"
}

alias bump="commit_bump"

git_cd_into() {
    # Change into the deepest directory holding every added, changed, and untracked file.
    # Fall back to the files the latest non-merge commit touched when the tree is clean.
    #
    # $ git status --short
    # >>  M tools/foo/bar/one.txt
    # >> ?? tools/foo/bar/baz/two.txt
    # $ cdi
    # >> cd tools/foo/bar

    local repository_root
    repository_root="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [[ -z "${repository_root}" ]]; then
        echo "Error: Not inside a git repository."
        return 1
    fi

    # List every changed path, one per line, relative to the repository root.
    local changed_paths
    changed_paths="$(
        git -c core.quotePath=false status --porcelain --untracked-files=all |
            sed -e 's/^...//' -e 's/^.* -> //' -e 's/^"\(.*\)"$/\1/'
    )"

    if [[ -z "${changed_paths}" ]]; then
        # Skip merges: their diff lists no files under `--name-only`.
        changed_paths="$(
            git \
                -c core.quotePath=false \
                log \
                --format="" \
                --max-count=1 \
                --name-only \
                --no-merges \
                2>/dev/null
        )"
        if [[ -z "${changed_paths}" ]]; then
            echo "Error: No changed files and no commits."
            return 1
        fi

        local latest_commit
        latest_commit="$(
            git log \
                --format="%s (%h)" \
                --max-count=1 \
                --no-merges
        )"
        echo "No changed files; using ${latest_commit}"
    fi

    # Shrink the common directory until it holds every changed path.
    local common_directory=""
    local directory
    local changed_path
    while IFS= read -r changed_path; do
        directory="$(dirname "${changed_path}")"

        if [[ -z "${common_directory}" ]]; then
            common_directory="${directory}"
            continue
        fi

        while [[ "${common_directory}" != "." && "${directory}/" != "${common_directory}/"* ]]; do
            common_directory="$(dirname "${common_directory}")"
        done
    done <<<"${changed_paths}"

    # Climb past directories a deletion removed.
    while [[ ! -d "${repository_root}/${common_directory}" ]]; do
        common_directory="$(dirname "${common_directory}")"
    done

    cd "${repository_root}/${common_directory}" &&
        l
}
alias cdi="git_cd_into"
alias ci="git_cd_into"

alias checkout="rc_checkout"

commit_clean_up() {
    # $ cu
    # >> git commit -m "Clean up"
    # $ cu the thing
    # >> git commit -m "Clean up the thing"
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="Clean up"
    else
        message="Clean up ${thing}"
    fi

    rc_commit "${message}"
}
alias cu="commit_clean_up"

commit_no_verify_clean_up() {
    # $ nvcu
    # >> git commit --no-verify -m "Clean up"
    # $ nvcu the thing
    # >> git commit --no-verify -m "Clean up the thing"
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="Clean up"
    else
        message="Clean up ${thing}"
    fi

    rc_commit_no_verify "${message}"
}
alias ncu="commit_no_verify_clean_up"
alias nvcu="commit_no_verify_clean_up"

# TODO: Implement `git cherry-pick' with selection using fzf.
alias cherry_pick="git cherry-pick"

git_clone() {
    # Clone the repository and change into the directory automatically.

    tmp_filename="/tmp/git_clone.txt"
    echo "" >"${tmp_filename}"

    set -o pipefail

    git clone --progress "${@}" 2>&1 |
        tee "${tmp_filename}"
    exit_code="${?}"

    set +o pipefail

    if [[ "${exit_code}" -ne 0 ]]; then
        return
    fi

    humanish_dir="$(
        cat "${tmp_filename}" |
            \grep "Cloning into '" |
            perl -pe "s/Cloning into '(.*)'\.\.\.$/\1/"
    )"
    echo "humanish_dir: ${humanish_dir}"

    rm "${tmp_filename}" &&
        cd "${humanish_dir}" &&
        l
}

alias clone="git_clone"
alias cm="rc_commit"
alias co="rc_checkout"
alias cob="rc_checkout_before"
alias commit="rc_commit"

git_continue() {
    local git_dir
    git_dir="$(git rev-parse --git-dir 2>/dev/null)"
    if [[ -z "${git_dir}" ]]; then
        echo "Error: Not inside a git repository."
        return 1
    fi

    # Check for Rebase (both apply and merge variants)
    if [[ -d "${git_dir}/rebase-apply" || -d "${git_dir}/rebase-merge" ]]; then
        git rebase --continue
    # Check for Revert (sequencer handles revert and cherry-pick)
    elif [[ -f "${git_dir}/sequencer/todo" ]] && grep -q "revert" "${git_dir}/sequencer/todo"; then
        git revert --continue
    else
        echo "Error: Nothing to continue detected."
        return 1
    fi
}
alias con="git_continue"
alias cont="git_continue"
alias cop="git checkout --patch"
alias create_patch_from_changes="patch_changes"
alias create_patch_from_last="patch_last"
alias d.="rc_diff ."

# Define `d1`..`dN` as single-commit diffs back from HEAD (`d3` = `git_diff_last HEAD~2`); `git status` lists as many unpushed commits as there are aliases.
# Use a function, not a global: Claude Code's shell snapshot drops plain variables.
diff_alias_count() {
    echo 20
}
define_default_diff_aliases() {
    local count
    local i

    count="$(diff_alias_count)"
    for ((i = 1; i <= count; i++)); do
        alias "d${i}=git_diff_last HEAD~$((i - 1))"
    done
}
define_default_diff_aliases

alias dcommit="git svn dcommit"
alias default="rc_checkout_default_branch"
alias delete_branch="git_delete_branch"

delete_commit() {
    # Delete the last commit and discard its changes.
    # Show the commit's log and diff first, then confirm, since the changes are
    # unrecoverable from the working tree once the reset lands.
    if ! git rev-parse --verify --quiet HEAD >/dev/null; then
        echo "no commits to delete"
        return 1
    fi

    git show HEAD

    local subject
    local response
    subject="$(git log --max-count=1 --format="%h %s" HEAD)"
    response="$(display_confirm_prompt_destructive "Delete commit ${subject}? [y/n]")"
    echo
    if [[ "${response}" =~ ^[Yy]$ ]]; then
        git reset --hard HEAD~1
    fi
}
alias delete_commit="delete_commit"

alias da="rc_diff_all"
alias delete_tag="git tag -d"
alias df="rc_diff"

# Catch `dfli` typed transposed.
alias dfil="git_diff_last --inline"

alias dfl.="git_diff_last ."
alias dfl="git_diff_last"
alias dflf="git_diff_last_files"
alias dfli="git_diff_last --inline"
alias dfm="git_diff_master"
alias difflast="git_diff_last"
alias difftool="git difftool"
alias dlf="git_diff_last"
alias drop="git_stash_drop"
alias dun="rc_diff_unstaged"
alias dw="rc_diff_unstaged"
alias edit_commit="git_rebase_interactive"
alias fetch="git fetch"
alias fetch_tags="rc_fetch_tags"
alias filemode="git config core.filemode false"

commit_fix() {
    # $ fix
    # >> git commit -m "Fix"
    # $ fix the thing
    # >> git commit -m "Fix the thing"
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="Fix"
    else
        message="Fix ${thing}"
    fi

    rc_commit "${message}"
}
alias fix="commit_fix"

# Match only a hex abbreviation that resolves to a commit, so a ref name git also reads as a subcommand (`stash`) still reaches git.
is_commit_hash() {
    local candidate="${1}"

    if [[ ! "${candidate}" =~ ^[0-9a-f]{4,40}$ ]]; then
        return 1
    fi

    git rev-parse \
        --quiet \
        --verify \
        "${candidate}^{commit}" \
        >/dev/null
}

conditional_g() {
    # Supports alias g with and without arguments.
    if [[ "${#}" -eq 0 ]]; then
        git_browser
    elif [[ "${#}" -eq 1 ]] && [[ -f "${1}" ]]; then
        git_browser "${1}"
    elif [[ "${#}" -eq 1 ]] && [[ -d "${1}" ]]; then
        git_browser "${1}"
    elif [[ "${#}" -eq 1 ]] && is_commit_hash "${1}"; then
        git_browser --select-commit="${1}"
    else
        git "${@}"
    fi

}
alias g="conditional_g"

# Put the gitk config back under dot-star. gitk saves on exit by renaming a temp file over the config path (savestuff), which swaps the symlink for a regular file holding the latest settings.
gitk_restore_symlink() {
    local config="${HOME}/.config/git/gitk"
    local tracked="${HOME}/.dot-star/tools/version_control/gitk"

    if [[ -f "${config}" ]] && [[ ! -L "${config}" ]]; then
        mv "${config}" "${tracked}"
        ln -s "${tracked}" "${config}"
    fi
}

# Refresh git's cached size for the gitk config after a rewrite of ignored settings only. git status reads a size change as an edit without running the gitk-ignore-listed filter (.gitattributes).
gitk_refresh_index() {
    local repo="${HOME}/.dot-star"
    local tracked="tools/version_control/gitk"
    local porcelain

    # Explain a repo marked bare, where the status below fails with a message that never names the cause.
    if ! "${repo}/tools/version_control/report_wrongly_bare_repo.sh" "${repo}" >&2; then
        return 1
    fi

    porcelain="$(git -C "${repo}" status --porcelain -- "${tracked}")"

    # Skip a clean file, so `s` polled by watch_status never takes the index lock.
    if [[ -z "${porcelain}" ]]; then
        return

    # Re-stage only when the filter leaves no real edit, so a genuine settings change stays unstaged.
    elif git -C "${repo}" diff --quiet -- "${tracked}"; then
        git -C "${repo}" add -- "${tracked}"
    fi
}

git_browser() {
    # Reclaim the config after direct `gitk` invocations that bypassed this wrapper.
    gitk_restore_symlink
    gitk_refresh_index
    command gitk "${@}"

    # Reclaim the config gitk just wrote on exit.
    gitk_restore_symlink
    gitk_refresh_index
}

alias g.="git_browser ."
alias gco="grep_checkout"
alias gconf="git_config"
alias gitconfig="git_config"
alias gitignore="git_ignore"
alias gitk.="git_browser ."
alias gitk="git_browser"
alias gk.="git_browser ."
alias gk="git_browser"
alias gm="grep_merge"
alias l.="rc_log ."
alias li="git_stash_list"
alias lint='git commit -m "Lint"'
alias list="git_stash_list"
alias lo="rc_log"
alias log="rc_log"
alias main="rc_checkout_default_branch"
alias master="rc_checkout_default_branch"
alias merge="rc_merge"
alias n="rc_commit_no_verify"
alias nv="rc_commit_no_verify"
git_patch_changes() {
    file_name="patch_$(uuidgen).patch"

    # Diff against HEAD so staged changes land in the patch too; a bare git diff sees only the unstaged ones.
    if git diff HEAD --quiet; then
        echo "No changes to patch."
        return 1
    fi
    git diff HEAD >"${file_name}"
    echo "Created patch file: ${file_name}"
}
alias patch_changes="git_patch_changes"
alias patch_last="git format-patch -n HEAD^"
alias pl="git_stash_pop_last"
alias pop="git_stash_pop"
alias pt="rc_fetch_tags"
alias pu="rc_pull"
alias pul="rc_pull"
alias pull="rc_pull"
alias pull_tags="rc_fetch_tags"
alias pull_with_rebase="rc_pull_with_rebase"
alias pus="rc_push"
alias pusx="rc_push_and_quit"
alias push="rc_push"
alias pux="rc_push_and_quit"
alias px="rc_push_and_quit"
alias rb="git_rebase"
alias rb0="git_rebase 10"
alias rb2="git_rebase 2"
alias rb3="git_rebase 3"
alias rb4="git_rebase 4"
alias rb5="git_rebase 5"
alias rb6="git_rebase 6"
alias rb7="git_rebase 7"
alias rb8="git_rebase 8"
alias rb9="git_rebase 9"

git_rebase_last_two() {
    # Squash the last two commits into one and commit right away with the two
    # original subjects stacked, then draft fresh commit-message alternatives
    # for the combined diff in the background; amend to one if you like.
    if ! git rev-parse --verify --quiet HEAD~2 >/dev/null; then
        echo "Error: need at least two commits above the root to squash"
        return 1
    elif ! git diff --cached --quiet; then
        echo "Error: staged changes would be folded into the squash; commit or unstage them first"
        return 1
    fi

    # Capture the two subjects before the reset wipes them.
    message_one="$(git log -1 --pretty=format:"%s" HEAD~1)"
    message_two="$(git log -1 --pretty=format:"%s" HEAD)"
    original_head="$(git rev-parse HEAD)"

    if ! git reset --soft HEAD~2; then
        return 1
    fi

    # Land the squash with the two subjects stacked (message_one, blank line,
    # message_two), so a commit exists even if you never pick an alternative.
    # Capture the diff first; the commit empties the index the draft reads from.
    combined_diff="$(git diff --cached)"
    if ! git commit --message "${message_one}" --message "${message_two}"; then
        # Put the two commits back; a failed commit leaves the branch reset.
        git reset --soft "${original_head}"
        echo "Error: squash commit failed; restored the two original commits"
        return 1
    fi

    echo "You're now on $(git log -1 --pretty=format:"%h %s")"

    claude_display_commit_message_options "Update the commit message based on the combined diff now that two commits were squashed into one. Original commit message #1: ${message_one}. Original commit message #2: ${message_two}." "${combined_diff}" &
}
alias rbl2="git_rebase_last_two"
alias rbl="git_rebase_last_two"

# Rebase the current branch onto <remote>'s <branch>.
git_pull_rebase() {
    local remote="${1}"
    local branch="${2}"

    # Paint git's "Successfully" green so the outcome stands out. Keep progress on through the pipe.
    git pull \
        --progress \
        --rebase \
        "${remote}" \
        "${branch}" 2>&1 |
        sed $'s/Successfully/\e[97;48;5;22m&\e[0m/'
}

git_rebase_master() {
    local_branches="refs/heads/"
    branches="$(
        git for-each-ref \
            --format="%(refname:short)" \
            "${local_branches}"
    )"

    if echo "${branches}" | grep -q "^master$"; then
        base_branch="master"
    elif echo "${branches}" | grep -q "^main$"; then
        base_branch="main"
    else
        echo 'Error: Neither "master" nor "main" branch was detected'
        return
    fi

    # Pick the remote: prefer origin, else the sole remote (e.g. `public`), never a guess among several.
    remotes="$(git remote)"
    if git remote get-url origin >/dev/null 2>&1; then
        remote="origin"
    elif [[ -z "${remotes}" ]]; then
        echo "Error: No remote configured"
        return 1
    elif [[ "$(echo "${remotes}" | wc -l)" -eq 1 ]]; then
        remote="${remotes}"
    else
        echo "Error: No origin remote and several others; pull one explicitly: git pull --rebase <remote> ${base_branch}"
        echo -e "\ngit pull options: $(git remote show)"
        return 1
    fi

    git_pull_rebase "${remote}" "${base_branch}"
}
alias rbm="git_rebase_master"

git_rebase_self() {
    # Rebase the current branch onto its remote tracking branch.
    current_branch="$(git rev-parse --abbrev-ref HEAD)"
    echo "rebasing current branch (${current_branch})"
    set -x
    git pull "origin" "${current_branch}" --rebase
    set +x
}

alias rbs="git_rebase_self"
alias re="git_rebase"
alias reb="git_rebase"
alias rebase="git_rebase"
alias rebase_pull="rc_pull_with_rebase"
alias s.="rc_status ."

git_revert_select_files() {
    # Reverts the specified files to their state in the previous commit.
    files_to_revert="${@}"
    set -x &&
        git checkout HEAD~1 -- ${files_to_revert} &&
        set +x &&
        echo "✅ Reverted files to the previous commit: ${files_to_revert}"
}
alias revert_select_files="git_revert_select_files"

git_shallow_clone() {
    # Shallow clone the repository and change into the directory.

    tmp_filename="/tmp/git_shallow_clone.txt"
    echo "" >"${tmp_filename}"

    git clone --depth 1 --progress "${@}" 2>&1 |
        tee "${tmp_filename}"

    humanish_dir="$(
        cat "${tmp_filename}" |
            grep "Cloning into '" |
            perl -pe "s/Cloning into '(.*)'\.\.\.$/\1/"
    )"

    rm "${tmp_filename}"

    cd "${humanish_dir}" &&
        l
}
alias shallow_clone="git_shallow_clone"

alias show="git_shows"
alias st="rc_status"
alias stash="git_stash"
alias tag="git tag"
alias tags="git tag --list | sort --reverse --version-sort | less -X -F"
alias unshallow="git fetch --unshallow"

view_diff() {
    commit="${1}"

    # View commit diff with headers.
    git log --max-count=1 --patch "${commit}~1" "${commit}"
}
alias view_diff="view_diff"

git_config() {
    filename=$(
        cat <<EOF | python -
import os


dirs = os.getcwd().split(os.sep)
for i, _ in enumerate(dirs):
    paths = dirs[:len(dirs) - i]
    paths.append('.git')
    paths.append('config')
    filename = os.path.join(os.sep, *paths)
    try:
        open(filename, 'r')
    except IOError:
        pass
    else:
        print(filename)
        break
EOF
    )
    if [[ -z "${filename}" ]]; then
        echo ".git/config not found"
    else
        v "${filename}"
    fi
}

git_delete_branch() {
    branch_name="$(rc_branches always | fzf --ansi --ignore-case)"
    branch_name="${branch_name#"${branch_name%%[![:space:]]*}"}"
    branch_name="$(echo "${branch_name}" | perl -pe 's/(.*) \(.*\)/\1/')"
    if [[ ! -z "${branch_name}" ]]; then
        git branch --delete -- "${branch_name}"
    fi
}

git_branches_clean_up() {
    # Delete local branches whose changes are already in the default
    # branch (via merge, squash, rebase, or cherry-pick). Skip the
    # default branch itself and any branch checked out in a worktree.
    # Refresh remote-tracking refs first so branches whose upstream was
    # deleted (e.g. squash-merged PRs) are recognized as absorbed.
    # Usage:
    #   $ branches_clean_up

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    # Pick the tracking remote: prefer origin, else the first configured remote.
    local remote=""
    if git remote | grep -qx "origin"; then
        remote="origin"
    elif [[ -n "$(git remote)" ]]; then
        remote="$(git remote | head -n 1)"
    fi

    # Drop stale remote-tracking refs so the deletes below see the remote's current state.
    if [[ -n "${remote}" ]]; then
        git fetch --prune "${remote}"
    fi

    # Resolve the main checkout (first `git worktree list` entry); deletes run there.
    local main_checkout
    main_checkout="$(git worktree list | awk 'NR==1 {print $1}')"
    if [[ -z "${main_checkout}" || ! -d "${main_checkout}" ]]; then
        echo "could not locate main checkout"
        return 1
    fi

    local default_branch
    if ! default_branch="$(git_default_branch "${main_checkout}")"; then
        echo "could not determine default branch in \"${main_checkout}\""
        return 1
    fi

    # Read each local branch paired with its worktree path (tab-separated; the
    # path is empty unless the branch is checked out somewhere).
    local branch
    local worktreepath
    while IFS=$'\t' read -r branch worktreepath; do
        # Never delete the default branch.
        if [[ "${branch}" == "${default_branch}" ]]; then
            continue
        # Skip branches checked out in a worktree; report only if absorbed.
        elif [[ -n "${worktreepath}" ]]; then
            if branch_is_absorbed "${main_checkout}" "${branch}" "${default_branch}"; then
                echo "skip \"${branch}\": checked out at \"${worktreepath}\""
            fi
            continue
        # Try the safe delete first; git's own ancestor check handles the easy case.
        elif git -C "${main_checkout}" branch --delete "${branch}" 2>/dev/null; then
            echo "deleted \"${branch}\""
            continue
        # Silently keep branches that still carry unmerged work.
        elif ! branch_is_absorbed "${main_checkout}" "${branch}" "${default_branch}"; then
            continue
        # Force-delete branches whose changes are absorbed via squash or rebase.
        elif ! git -C "${main_checkout}" branch --delete --force "${branch}"; then
            echo "failed to delete \"${branch}\""
            continue
        fi

        echo "deleted \"${branch}\""
    done < <(git -C "${main_checkout}" for-each-ref --format='%(refname:short)%09%(worktreepath)' refs/heads/)
}
alias bcu="git_branches_clean_up"
alias branches_clean_up="git_branches_clean_up"
alias git_prune_branches="git_branches_clean_up"
alias prune_branches="git_branches_clean_up"

git_diff_master() {
    local_branches="refs/heads/"
    branches="$(
        git for-each-ref \
            --format="%(refname:short)" \
            "${local_branches}"
    )"

    if echo "${branches}" | grep -q "^main$"; then
        branch_to_compare="origin/main"
    elif echo "${branches}" | grep -q "^master$"; then
        branch_to_compare="origin/master"
    else
        echo 'Error: Neither "master" nor "main" branch was detected'
        return
    fi

    first_unmerged_commit="$(git log "${branch_to_compare}..HEAD" --oneline --format=%H | tail -n 1)"
    if [[ -z "${first_unmerged_commit}" ]]; then
        echo "(no local unmerged commits found)"
    else
        git diff "${first_unmerged_commit}~1"
    fi
}

git_diff_conflicts() {
    # List unmerged files and the line numbers of their conflict markers.
    # Surface conflicts directly because the combined `git diff` is empty for
    # delete/modify, add/add, and rename conflicts, and `git log` shows an
    # unrelated commit while a merge or rebase is in progress.
    local conflicted_files
    conflicted_files="$(git diff --name-only --diff-filter=U)"
    if [[ -z "${conflicted_files}" ]]; then
        return 1
    fi

    echo "Unmerged paths:"
    echo "${conflicted_files}" |
        sed 's/^/  /'
    echo

    # Print conflict markers with line numbers per file. Delete/modify and
    # rename conflicts leave no markers in the working tree; flag those instead.
    while IFS= read -r conflicted_file; do
        echo "${conflicted_file}:"
        if ! grep --line-number --extended-regexp --color=auto '^(<{7}|={7}|>{7}|[|]{7})' -- "${conflicted_file}"; then
            echo "  (no conflict markers; delete/modify or rename conflict)"
        fi
        echo
    done <<<"${conflicted_files}"
}

git_sum_numstat_lines() {
    # Sum added plus deleted lines over the `--numstat` rows on stdin. Count
    # only `<added>\t<deleted>\t<path>` rows, which skips the commit headers
    # `git log --numstat` prints and the `-\t-` rows of binary files.
    awk 'BEGIN { FS = "\t" } $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { sum += $1 + $2 } END { print sum + 0 }'
}

git_diff_hiding_whitespace() {
    # Print a banner and succeed when a diff is mostly whitespace-only lines (a
    # reindent), so the caller renders it with --ignore-all-space and shows the
    # banner above the diff. Takes the diff's git subcommand and arguments,
    # e.g. `diff --cached`.
    local subcommand="${1}"
    shift

    # Collapse only past a screenful or so of whitespace-only lines; fewer than
    # that skim past on their own, and hiding them would cost more than it saves.
    local whitespace_lines_floor=20
    local changed_lines
    local real_lines
    local whitespace_lines
    changed_lines="$(git "${subcommand}" --numstat "${@}" 2>/dev/null |
        git_sum_numstat_lines)"
    real_lines="$(git "${subcommand}" --numstat --ignore-all-space "${@}" 2>/dev/null |
        git_sum_numstat_lines)"
    whitespace_lines=$((changed_lines - real_lines))
    if ((whitespace_lines <= real_lines)) || ((whitespace_lines < whitespace_lines_floor)); then
        return 1
    fi

    git_diff_banner "whitespace-heavy diff" "hiding ${whitespace_lines} of ${changed_lines} changed lines that differ only in whitespace (rerun with --full to see them)"
}

git_diff_banner() {
    # Print a banner as a filled blue label badge, a plain colon and its
    # message, so a note above a diff stands out from the commit header
    # beneath it instead of reading as one more plain line. Keep the colon and
    # message in the default color, so the colon reads as a quiet separator
    # rather than part of the highlight.
    local label="${1}"
    local message="${2}"
    printf '\033[97;48;5;33m %s \033[0m: %s\n' "${label}" "${message}"
}

git_diff_paged_with_banner() {
    # Show a banner above a diff inside git's pager, so the banner stays on
    # screen while paging instead of hiding behind the pager's alternate screen
    # until quit. Takes the banner text, how to show the diff ("lines" for
    # git's line diff, "words" for a word diff), then the git subcommand and
    # arguments that produce the diff. Force color, since git sees a pipe
    # rather than the terminal.
    local banner="${1}"
    local diff_style="${2}"
    local subcommand="${3}"
    local pager
    shift 3

    pager="$(git var GIT_PAGER)"

    # Pin the banner atop less while the diff scrolls. Pass it through LESS,
    # which delta's less and a plain less both read. Skip an older less, which
    # would halt on the unknown option.
    local wrap_lines=false
    if less_supports_header; then
        # Wrap long lines ahead of a plain less, which cuts them off while it
        # pins the banner. Leave other pagers alone: delta wraps its own lines.
        if [[ "${pager%% *}" == "less" ]]; then
            wrap_lines=true
            banner="$(printf '%s\n' "${banner}" | git_wrap_colored_lines)"
        fi

        local banner_lines
        banner_lines="$(printf '%s\n' "${banner}" | wc -l | tr -d ' ')"
        local -x LESS="${LESS:+${LESS} }--header=${banner_lines}"
    fi

    {
        echo "${banner}"
        echo
        if [[ "${diff_style}" == "words" ]]; then
            git --no-pager "${subcommand}" --color=never "${@}" | git_render_word_diff
        else
            git --no-pager "${subcommand}" --color=always "${@}"
        fi
    } |
        if "${wrap_lines}"; then
            git_wrap_colored_lines
        else
            cat
        fi |
        eval "${pager}"
}

git_delta_background() {
    # Print the last #rrggbb color in a delta style from git config, or the
    # fallback when the style names none (unset, or ending in a named color).
    local style_key="${1}"
    local fallback="${2}"
    local background

    # Read an unset style or one naming no color as empty, never as a failure,
    # so a caller running under pipefail reaches the fallback.
    background="$(
        git config --get "${style_key}" |
            command grep --only-matching --extended-regexp '#[0-9a-fA-F]{6}' |
            tail -n 1
    )" || true
    if [[ -n "${background}" ]]; then
        echo "${background}"
    else
        echo "${fallback}"
    fi
}

git_render_word_diff() {
    # Render a plain diff from stdin as a word diff that keeps every line
    # break, which git's own word diff drops for a line removed whole. Paint
    # changed words with delta's removed and added line backgrounds, so a
    # subtle word change stands out as much as a changed line.
    local old_color
    local new_color

    # Fall back to delta's own dark-theme defaults, so a machine without delta
    # styles still gets readable backgrounds.
    old_color="$(git_delta_background "delta.minus-style" "#3f0001")"
    new_color="$(git_delta_background "delta.plus-style" "#002800")"
    python3 "${HOME}/.dot-star/tools/version_control/render_word_diff_by_line_pairs.py" \
        --old-color="${old_color}" \
        --new-color="${new_color}"
}

git_wrap_colored_lines() {
    # Wrap colored text to the terminal's width, keeping colors across breaks.
    python3 "${HOME}/.dot-star/tools/version_control/wrap_colored_lines.py"
}

less_supports_header() {
    # Succeed when the installed less can pin header lines (less 600 and up).
    # Match on captured help text, since a pipe into `grep --quiet` can cut less
    # off early and fail the check under pipefail.
    local less_help
    less_help="$(command less --help)"
    [[ "${less_help}" == *"--header"* ]]
}

git_diff_changed_bytes() {
    # Count the bytes on the removed and added lines of a diff read from stdin,
    # skipping the ---/+++ file headers. Bypass the grep alias, whose
    # --line-number prefix would hide the headers from the second filter.
    # Drop each line's indentation, which a word diff never marks, so an
    # indented line diff doesn't score its indent as unchanged text.
    command grep --extended-regexp '^[-+]' |
        command grep --extended-regexp --invert-match '^(\+\+\+|---) ' |
        sed -E 's/^([-+])[[:space:]]+/\1/' |
        wc -c |
        tr -d ' '
}

# Split punctuation into its own word so a word diff shows `match {+reliably+}.`
# rather than replacing all of `match.`. Pass it as a flag: a diff driver's own
# regex (markdown's included) outranks `diff.wordRegex` in git config.
GIT_DIFF_WORD_REGEX='[[:alnum:]_]+|[^[:space:]]'

git_diff_words_percent() {
    # Print how much of the text a diff rewrites actually changed, as a
    # percentage, given the `git` arguments that produce the diff (e.g. `log
    # --max-count=1 --patch`). A line diff paints a whole line as removed and
    # re-added when one token changes, so a file kept one paragraph per line
    # shows a renumbered list as a rewrite of every paragraph. Measure the
    # bytes a word diff marks changed against the bytes the line diff marks
    # changed; a low percentage means the line diff is mostly unchanged text.
    # Print nothing for an empty diff.
    local subcommand="${1}"
    local line_bytes
    local word_bytes
    shift

    # Insert the measuring flags right after the subcommand, since git rejects
    # an option after a path. Skip whitespace-only lines on both sides, as
    # the word diff does, so a reindent never scores as unchanged text.
    line_bytes="$(git --no-pager "${subcommand}" --color=never --ignore-all-space "${@}" | git_diff_changed_bytes)"
    if [[ "${line_bytes}" -eq 0 ]]; then
        return
    fi

    word_bytes="$(
        git \
            --no-pager \
            "${subcommand}" \
            --color=never \
            --ignore-all-space \
            --word-diff=porcelain \
            --word-diff-regex="${GIT_DIFF_WORD_REGEX}" \
            "${@}" |
            git_diff_changed_bytes
    )"
    echo "$((100 * word_bytes / line_bytes))"
}

git_diff_switching_to_words() {
    # Show a diff above an optional banner, switching to a word diff when the
    # line diff would mostly repeat text that didn't change. Takes whether to
    # announce the git command it runs (true or false), the word diff mode
    # ("auto" to switch when it pays, "inline" never, "words" always), the
    # banner (empty for none), then the git subcommand and arguments that
    # produce the diff, e.g. `log --max-count=1 --patch`.
    local announce="${1}"
    local word_diff_mode="${2}"
    local banner="${3}"
    local subcommand="${4}"
    shift 4

    local newline=$'\n'
    local words_percent
    local word_diff_reason=""
    local diff_style="lines"
    if [[ "${word_diff_mode}" == "words" ]]; then
        word_diff_reason="asked for with --words"
    elif [[ "${word_diff_mode}" == "auto" ]]; then
        words_percent="$(git_diff_words_percent "${subcommand}" "${@}")"

        # Switch to a word diff when the line diff would mostly repeat unchanged text, like a renumbered list.
        # Set the cutoff where the line diff stops showing mostly real change.
        if [[ -n "${words_percent}" && "${words_percent}" -lt 50 ]]; then
            word_diff_reason="${words_percent}% of the rewritten text changed"
        fi
    fi

    if [[ -n "${word_diff_reason}" ]]; then
        diff_style="words"
        banner+="${banner:+${newline}}$(git_diff_banner "word diff" "${word_diff_reason}")"

        # Page with less: delta reads a word diff's "-" lines as removed and paints over their colors.
        # Keep the alternate screen (no --no-init) so the trackpad scrolls less.
        local -x GIT_PAGER="less --quit-if-one-screen --RAW-CONTROL-CHARS"
    fi

    # Announce the command with its final arguments, so the line names the
    # whitespace flags actually in play. Route it through the pager with the
    # banner, so it stays on screen while paging.
    if "${announce}"; then
        local command_line="git ${subcommand} $*"
        if [[ -n "${banner}" ]]; then
            banner+="${newline}${newline}${command_line}"
        else
            echo "${command_line}"
        fi
    fi

    if [[ -n "${banner}" ]]; then
        git_diff_paged_with_banner "${banner}" "${diff_style}" "${subcommand}" "${@}"
    else
        git "${subcommand}" "${@}"
    fi
}

git_is_commit() {
    # Succeed when the argument names a commit rather than a path or flag.
    git rev-parse \
        --quiet \
        --verify \
        "${1}^{commit}" >/dev/null
}

git_diff_commit() {
    # Show one commit's diff, picked by git log arguments. Render two kinds of
    # noisy diff so the real change stays readable:
    # - Show a renumbering as a word diff, so a changed list number doesn't
    #   remove and re-add every long line around it.
    # - Show a reindent with its whitespace-only lines hidden, so the real
    #   change isn't intermixed with adds and removes that differ only in
    #   indentation.
    # Takes whether to keep whitespace-only lines (true or false) and the word
    # diff mode ("auto", "inline" or "words"), then the git log arguments.
    local full_diff="${1}"
    local word_diff_mode="${2}"
    shift 2

    # Collapse a whitespace-heavy diff first, so the word-diff check below
    # judges a reindent by its real lines rather than its whitespace noise.
    local banner=""
    if ! "${full_diff}" && banner="$(git_diff_hiding_whitespace log --max-count=1 "${@}")"; then
        set -- --ignore-all-space "${@}"
    fi

    # Show a merge's combined diff the way `git show` does, where a bare
    # `--patch` prints only its header.
    git_diff_switching_to_words false "${word_diff_mode}" "${banner}" log --max-count=1 --patch --cc "${@}"
}

git_diff_last() {
    # Display diff of last commit, optionally narrowed by git log flags or a
    # path.
    clear

    # Pull the alias-level flags out of the arguments before any reach git:
    # --full keeps a whitespace-heavy diff from being collapsed and --inline or
    # --words skips the word-diff check. Note whether a commit was named, as
    # the `dN` aliases do.
    local full_diff=false
    local word_diff_mode="auto"
    local named_commit=false
    local -a log_args
    local arg
    for arg in "${@}"; do
        if [[ "${arg}" == "--full" ]]; then
            full_diff=true
        elif [[ "${arg}" == "--inline" ]]; then
            word_diff_mode="inline"
        elif [[ "${arg}" == "--words" ]]; then
            word_diff_mode="words"
        elif [[ "${arg}" == "-"* ]]; then
            log_args+=("${arg}")
        elif git_is_commit "${arg}"; then
            named_commit=true
            log_args+=("${arg}")
        else
            log_args+=("${arg}")
        fi
    done
    set -- "${log_args[@]}"

    # Show conflict markers during a merge or rebase, not the unrelated last
    # commit, unless a commit was named, since that's what was asked for.
    if ! "${named_commit}"; then
        if git_diff_conflicts; then
            return
        fi
    fi

    git_diff_commit "${full_diff}" "${word_diff_mode}" "${@}"
}

git_diff_last_files() {
    # List file paths changed in last commit, optionally scoped to a path.

    # Clear only when stdout is a terminal, so command substitution like
    # `md5sum $(dflf)` doesn't capture the clear escape codes as a filename.
    if [[ -t 1 ]]; then
        clear
    fi

    # Exclude deletions so the list only names paths still on disk. Callers feed
    # it to file-consuming commands like `sy $(dflf)`, which fail on a path the
    # last commit deleted.

    # List files changed in last commit of project when path is not specified.
    if [[ -z "${1}" ]]; then
        git log \
            --diff-filter=d \
            --format= \
            --max-count=1 \
            --name-only

    # List files changed in last commit under path when path is specified.
    else
        file_path="${1}"
        git log \
            --diff-filter=d \
            --format= \
            --max-count=1 \
            --name-only \
            "${file_path}"
    fi
}

git_edit_last_files() {
    # Open files changed in the last commit in the editor, optionally scoped to
    # a path.
    local root_dir
    root_dir="$(git rev-parse --show-toplevel)"

    # Open the unmerged files while a merge or rebase is in progress, matching
    # what git_diff_last lists; the last commit is unrelated to the conflict.
    local files_to_edit
    files_to_edit="$(git diff --name-only --diff-filter=U)"
    if [[ -z "${files_to_edit}" ]]; then
        files_to_edit="$(git log --max-count=1 --name-only --format= "${@}")"
    fi

    # Collect the changed paths, skipping the blank lines the empty --format
    # emits between commits.
    local paths=()
    while IFS= read -r file; do
        if [[ -n "${file}" ]]; then
            # Anchor each path to the repo root so the files open regardless of
            # the current directory.
            paths+=("${root_dir}/${file}")
        fi
    done <<<"${files_to_edit}"

    if [[ ${#paths[@]} -eq 0 ]]; then
        echo "No files changed in last commit."
        return
    fi

    edit "${paths[@]}"
}
alias vdf="git_edit_last_files"
alias vdfl="git_edit_last_files"
alias vdflf="git_edit_last_files"

git_versions() {
    # Build one throwaway repo per candidate version of a tracked file, so
    # `cd version_N && git diff` shows exactly that candidate against the file
    # as committed. A loose copy would diff as nothing, and a worktree would
    # register on the real repo.
    # Usage:
    #   $ versions <out-dir> <tracked-file> <candidate-file>...
    if [[ "${#}" -lt 3 ]]; then
        echo "Usage: versions <out-dir> <tracked-file> <candidate-file>..." >&2
        return 2
    fi

    local out_dir="${1}"
    local tracked_file="${2}"
    shift 2

    if [[ ! -f "${tracked_file}" ]]; then
        echo "No such file: ${tracked_file}" >&2
        return 1
    fi

    # Resolve a symlink to the file it points at, so a dotfile linked in from
    # its repo (e.g. ~/.claude/CLAUDE.md) finds that repo.
    tracked_file="$(realpath "${tracked_file}")"

    local repo_root
    repo_root="$(command git -C "$(dirname "${tracked_file}")" rev-parse --show-toplevel 2>/dev/null)"
    if [[ -z "${repo_root}" ]]; then
        echo "Not inside a git repository: ${tracked_file}" >&2
        return 1
    fi

    local tracked_path
    tracked_path="$(command git -C "$(dirname "${tracked_file}")" ls-files --full-name -- "$(basename "${tracked_file}")")"
    if [[ -z "${tracked_path}" ]]; then
        echo "Not tracked by git: ${tracked_file}" >&2
        return 1
    fi

    local baseline
    baseline="$(mktemp)"
    if ! command git -C "${repo_root}" show "HEAD:${tracked_path}" >"${baseline}"; then
        echo "Not in the last commit: ${tracked_path}" >&2
        rm -f "${baseline}"
        return 1
    fi

    # Keep the extension so the diff driver and syntax highlighting still apply.
    local file_name
    local extension=""
    file_name="$(basename "${tracked_path}")"
    if [[ "${file_name}" == *"."* ]]; then
        extension=".${file_name##*.}"
    fi

    mkdir -p "${out_dir}"
    out_dir="$(realpath "${out_dir}")"

    # Declare the loop's variables once; zsh prints a variable that `local` redeclares.
    local index=0
    local candidate
    local version_dir
    local version_file
    local added
    local removed
    local compare_status
    local failed=0
    for candidate in "${@}"; do
        index=$((index + 1))
        version_dir="${out_dir}/version_${index}"
        version_file="version${index}${extension}"

        cmp --silent "${candidate}" "${baseline}"
        compare_status="${?}"

        # Skip a candidate that matches the committed file; its repo would show an empty diff.
        if [[ "${compare_status}" -eq 0 ]]; then
            echo "version_${index}: ${candidate} matches the committed file; no repo built"
            continue
        elif [[ "${compare_status}" -ne 1 ]]; then
            # Fail a candidate cmp couldn't read before building a repo that would hold only the baseline.
            echo "Can't read \"${candidate}\"; no repo built for version_${index}" >&2
            failed=1
            continue
        fi

        # Refuse to overwrite a repo from an earlier run.
        if [[ -e "${version_dir}" ]]; then
            echo "Already exists, not overwriting: ${version_dir}" >&2
            continue
        fi

        command git init --quiet "${version_dir}"
        cp "${baseline}" "${version_dir}/${version_file}"
        command git -C "${version_dir}" add -- "${version_file}"
        command git \
            -C "${version_dir}" \
            -c user.name="versions" \
            -c user.email="versions@localhost" \
            commit \
            --quiet \
            --no-verify \
            --message="Add committed ${tracked_path}"
        cp "${candidate}" "${version_dir}/${version_file}"

        read -r added removed _ < <(command git -C "${version_dir}" diff --numstat)
        echo "${version_dir} (${added}+, ${removed}-; ${candidate})"
    done

    rm -f "${baseline}"
    return "${failed}"
}
alias versions="git_versions"

git_ignore() {
    touch .gitignore
    vim .gitignore
}

git_rebase() {
    # $ rebase
    # git rebase -i HEAD~2
    #
    # $ rebase 3
    # git rebase -i HEAD~3
    #
    # $ rebase 4
    # git rebase -i HEAD~4
    #
    # $ rebase abc1234
    # edit-pause on abc1234 (delegates to git_rebase_edit)

    # Treat a bare 1-2 digit arg as a commit count; anything else is a
    # commit hash to edit-pause on (a real short hash is >= 4 hex chars).
    if [[ -n "${1}" ]] && [[ ! "${1}" =~ ^[0-9]{1,2}$ ]]; then
        git_rebase_edit "${1}"
        return
    fi

    if [[ "${#}" -eq 0 ]]; then
        target="HEAD~2"
    else
        target="HEAD~${1}"
    fi

    set -x
    git rebase -i "${target}"
    set +x
}

git_rebase_interactive() {
    thing="${1}"

    if [[ "${thing}" != *"^" ]]; then
        thing="${thing}^"
    fi

    set -x
    git rebase --interactive "${thing}"
    set +x
}

git_rebase_edit() {
    # Rebase so it pauses right after <commit> for a `git commit --amend`, then
    # finish with `cont`. Mark the commit's todo line `edit` automatically, so
    # no editor opens.
    #
    # $ rbe abc1234
    # ... edit files, git add, git commit --amend ...
    # $ cont

    if [[ -z "${1}" ]]; then
        echo "usage: rbe <commit>"
        return 1
    fi

    # Normalize to git's short hash so the pattern matches the todo's hashes.
    commit="$(git rev-parse --short "${1}")" || return 1

    set -x
    GIT_SEQUENCE_EDITOR="perl -i -pe 's/^pick (${commit}\\w*)/edit \$1/'" \
        git rebase --interactive "${commit}^"
    set +x
}
alias rbe="git_rebase_edit"

git_reset_author() {
    git commit --amend --reset-author
}
alias reset_author="git_reset_author"

git_stash() {
    if [[ "${#}" -eq 0 ]]; then
        message="$(display_input_prompt "Enter stash message:")"
    else
        message="${@}"
    fi

    if [ -z "${message}" ]; then
        message="Stash $(date)"
    fi

    set -x
    git stash save --include-untracked "${message}"
    set +x
}

git_stash_apply() {
    # Apply the specified git stash.
    # Usage: apply 0
    git stash apply "stash@{$@}"
}

git_stash_drop() {
    # Drop the selected git stash.
    exit_with_code=true
    local git_stash="$(git_stash_list "${exit_with_code}")"
    exit_code="${?}"
    if [[ "${exit_code}" -eq 1 ]]; then
        # Display "(no stashes found)".
        echo "${git_stash}"
    elif [[ ! -z "${git_stash}" ]]; then
        # Confirm before dropping the selected git stash.
        response="$(display_confirm_prompt_destructive "Drop stash ${git_stash}?")"
        if [[ "${response}" =~ ^[Yy]$ ]]; then
            echo
            git stash drop "${git_stash}"
        fi
    fi
}

git_stash_list() {
    exit_with_code="${1}"
    if [[ -z "${exit_with_code}" ]]; then
        exit_with_code=false
    fi

    result="$(git stash list |
        fzf \
            --exit-0 \
            --info="hidden" \
            --preview='stash=$(echo {} | sed "s/}.*/}/"); git stash show --patch --include-untracked "${stash}" --color=always' \
            --preview-window="up:100")"
    exit_code="${?}"
    if [[ "${exit_code}" -eq 0 ]]; then
        local git_stash="$(echo ${result} | sed "s/}.*/}/")"
        echo "${git_stash}"
    elif [[ "${exit_code}" -eq 1 ]]; then
        echo "(no stashes found)"
        if ${exit_with_code}; then
            exit "${exit_code}"
        fi
    elif [[ "${exit_code}" -eq 2 ]]; then
        echo "(fzf error)"
        if ${exit_with_code}; then
            exit "${exit_code}"
        fi
    elif [[ "${exit_code}" -eq 130 ]]; then
        # Handle Ctrl-C and Esc exit gracefully.
        return
    fi
}

git_stash_pop() {
    # Pop the selected git stash.
    exit_with_code=true
    local git_stash="$(git_stash_list "${exit_with_code}")"
    exit_code="${?}"
    if [[ "${exit_code}" -eq 1 ]]; then
        # Display "(no stashes found)".
        echo "${git_stash}"
    elif [[ ! -z "${git_stash}" ]]; then
        # Display stash.
        git stash show --patch --include-untracked "${git_stash}"

        # Confirm before popping the selected git stash.
        response="$(display_confirm_prompt_info "Pop stash ${git_stash}?")"
        if [[ "${response}" =~ ^[Yy]$ ]]; then
            echo
            git_stash_pop_ref "${git_stash}"
        fi
    fi
}

git_stash_pop_ref() {
    # Pop the given git stash, keeping it and warning when it doesn't pop cleanly.
    local git_stash="${1}"
    local pop_output
    pop_output="$(git stash pop "${git_stash}" 2>&1)"
    local pop_exit_code="${?}"
    if [[ "${pop_exit_code}" -ne 0 ]]; then
        echo "${pop_output}" >&2
        echo
        echo -e "\033[38;5;160mWARNING: stash did not pop cleanly — ${git_stash} was kept.\033[39m" >&2
        return "${pop_exit_code}"
    fi

    # Prefix the "Dropped stash@..." line with a check mark so a clean pop is verifiable at a glance.
    echo "${pop_output}" |
        sed "s/^Dropped /✅ Dropped /"
}

git_stash_pop_last() {
    # Pop the most recent git stash, skipping the picker and the confirm prompt.
    if ! git rev-parse --quiet --verify "refs/stash" >/dev/null; then
        echo "(no stashes found)"
        return 1
    fi

    git_stash_pop_ref "stash@{0}"
}

git_stash_show() {
    # Show the specified git stash.
    # Usage:
    #   $ show 0
    git stash show -p "stash@{$@}"
}

looks_like_commit_hash() {
    # Succeed when the argument is hash-shaped and names no file or directory.
    if [[ -e "${1}" ]]; then
        return 1
    elif [[ "${1}" =~ ^[0-9a-f]{7,40}$ ]]; then
        return 0
    else
        return 1
    fi
}

git_show() {
    # Show the specified git commit, as a word diff when it mostly rewords
    # long lines, the way `dfl` does, unless word_diff_mode is "inline"
    # (never) or "words" (always).
    # Usage:
    #   $ show <commit-hash>
    #   $ show <commit-hash>:path/to/file.txt
    local word_diff_mode="${1}"
    shift

    git_diff_switching_to_words false "${word_diff_mode}" "" show "${@}"
}

git_shows() {
    # Handle both git stash show and git show based on parameters passed.
    if [[ "${1}" =~ ^[0-9]+$ ]]; then
        git_stash_show "${1}"
    else
        git_show "auto" "${@}"
    fi
}

git_with_warnings() {
    # Pass git's stderr through grep so WARNING-style lines stand out
    # (forced updates, rejected pushes, GitHub security notices, bare WARNING markers).
    # Paint each marker by how loudly it needs to land:
    # - Show "rejected" in bright red, since a rejected push is an outright failure.
    # - Show "forced update" on a yellow background, since rewritten history deserves a second look.
    # - Show only the "error:" and "hint:" prefixes in git's red and yellow; git paints those whole lines, but only on a terminal, which this pipe never is.
    # - Show the remaining markers in orange.
    # Leave stdout and pagers untouched.
    command git "${@}" 2> >(
        GREP_COLORS="mt=01;38;5;196" \
            \grep --line-buffered --color=always --extended-regexp \
            'rejected|$' |
            GREP_COLORS="mt=01;30;43" \
                \grep --line-buffered --color=always --extended-regexp \
                'forced update|$' |
            GREP_COLORS="mt=31" \
                \grep \
                --line-buffered \
                --color=always \
                --extended-regexp \
                '^error:|$' |
            GREP_COLORS="mt=33" \
                \grep \
                --line-buffered \
                --color=always \
                --extended-regexp \
                '^hint:|$' |
            GREP_COLORS="mt=01;38;5;208" \
                \grep --line-buffered --color=always --extended-regexp \
                'WARNING|warning|vulnerabilit(y|ies)|^remote: GitHub|$' >&2
    )
}
alias git="git_with_warnings"

is_g() {
    search=$(find . -mindepth 1 -maxdepth 1 -type f -print -quit | xargs g4 log -m 1 2>/dev/null)
    if [ ! -z "${search}" ]; then
        return 0
    fi

    return 1
}

is_git() {
    git log -1 &>/dev/null
    if [ $? -eq 0 ]; then
        return 0
    else
        # Check again in case this is a new repository that doesn't have
        # history.
        git status &>/dev/null
        if [ $? -eq 0 ]; then
            return 0
        fi
    fi

    return 1
}

rc_add() {
    git add "$@"
}

rc_branch() {
    # Print the current branch alone when piped, not the whole list.
    # Give `branch | c' a pasteable name, free of markers and indentation.
    if [[ -t 1 ]]; then
        git branch
        return
    fi

    # Name the commit on a detached HEAD, where there is no branch to print.
    local current_branch
    current_branch="$(git branch --show-current)"
    if [[ -z "${current_branch}" ]]; then
        git rev-parse --short HEAD
    else
        echo "${current_branch}"
    fi
}

rc_branches() {
    # Display a list of local branches.
    # An improvement on `git branch --all'.
    # Pass "always" to keep the colors through a pipe, as the fzf pickers do.
    local color_mode="${1:-auto}"

    local_branches="refs/heads/"

    # Name the colors as placeholders so `--color' can drop them when piped,
    # letting `branches | c' copy text instead of escape codes.
    git for-each-ref \
        --color="${color_mode}" \
        --sort="committerdate" \
        --format='%(color:yellow)%(refname:short)%(color:reset) %(color:green)(%(committerdate:relative))%(color:reset)' \
        "${local_branches}"
}

rc_checkout() {
    if [[ "${#}" -eq 0 ]]; then
        # Display list of branches to checkout when no parameters have been
        # passed.
        branch_name="$(rc_branches always | fzf --ansi --ignore-case)"
        branch_name="${branch_name#"${branch_name%%[![:space:]]*}"}"
        branch_name="$(echo "${branch_name}" | perl -pe 's/(.*) \(.*\)/\1/')"
        if [[ ! -z "${branch_name}" ]]; then
            set -x
            git checkout "${branch_name}"
            set +x
        fi
    elif [[ "${#}" -eq 1 ]]; then
        # Attempt to checkout the branch by its exact name first, so a
        # branch with intentional uppercase resolves to its true name.
        if git checkout "${1}" 2>/dev/null; then
            return
        fi

        # Retry lowercased so keyword lookups stay case-forgiving.
        branch_name="$(echo "${1}" | lower)"
        if git checkout "${branch_name}" 2>/dev/null; then
            return
        fi

        # Switch to the worktree holding the branch when git refuses to check
        # it out here because the branch is already checked out in a worktree.
        worktree_path="$(
            git worktree list --porcelain |
                awk -v ref="branch refs/heads/${branch_name}" '
                    /^worktree / { sub(/^worktree /, ""); path = $0 }
                    $0 == ref { print path; exit }
                '
        )"
        if [[ ! -z "${worktree_path}" ]]; then
            cd "${worktree_path}"
            return
        fi

        # Attempt to checkout the branch filtering by keyword.
        branch_name="$(
            rc_branches always |
                \grep "${branch_name}" |
                trim |
                fzf --ansi --ignore-case --select-1
        )"
        branch_name="${branch_name#"${branch_name%%[![:space:]]*}"}"
        branch_name="$(echo "${branch_name}" | perl -pe 's/(.*) \(.*\)/\1/')"

        git checkout "${branch_name}"
    else
        git checkout "$@"
    fi
}

rc_checkout_before() {
    # Checks out the commit before the specified commit hash.
    commit_hash="${1}"
    commit_before="$(git rev-parse "${commit_hash}^")"

    # echo "commit_hash: ${commit_hash}"
    # echo "commit_before: ${commit_before}"

    git checkout "${commit_before}"
}

rc_commit() {
    if [[ $# == 0 ]]; then
        git commit
    else
        git commit -m "${@}"
    fi
}

rc_commit_no_verify() {
    if [[ $# == 0 ]]; then
        git commit --no-verify
    else
        git commit --no-verify -m "${@}"
    fi
}

git_diff_announced() {
    # Echo a git diff command, then run it, so the output names which diff it
    # shows. Collapse a whitespace-heavy diff with --ignore-all-space unless
    # full_diff is true; the echoed line then carries the added flag. Show a
    # mostly reworded diff as a word diff, the way `dfl` does, unless
    # word_diff_mode is "inline" (never) or "words" (always).
    local full_diff="${1}"
    local word_diff_mode="${2}"
    shift 2

    local banner=""
    if ! "${full_diff}" && banner="$(git_diff_hiding_whitespace "${@}")"; then
        set -- "${1}" --ignore-all-space "${@:2}"
    fi

    git_diff_switching_to_words true "${word_diff_mode}" "${banner}" "${@}"
}

rc_diff() {
    clear

    # Pull the alias-level flags out of the arguments before any reach git:
    # --full keeps a whitespace-heavy diff from being collapsed and --inline
    # or --words skips the word-diff check for that one diff.
    local full_diff=false
    local word_diff_mode="auto"
    local -a diff_args
    local arg
    for arg in "${@}"; do
        if [[ "${arg}" == "--full" ]]; then
            full_diff=true
        elif [[ "${arg}" == "--inline" ]]; then
            word_diff_mode="inline"
        elif [[ "${arg}" == "--words" ]]; then
            word_diff_mode="words"
        else
            diff_args+=("${arg}")
        fi
    done
    set -- "${diff_args[@]}"

    if is_git; then
        # No arguments passed to `git diff'.
        if [[ $# == 0 ]]; then

            # Surface conflict markers up front when a merge or rebase is in
            # progress. The combined `git diff` below is empty for delete/modify
            # and rename conflicts, so show the unmerged paths first regardless.
            git_diff_conflicts

            # Show the "Unmerged paths" diff over the staged one during an
            # interactive rebase, since those files block it. Detect the rebase
            # the way wt_status_check_rebase() does:
            # https://github.com/git/git/blob/79bdd48716a4c455bdc8ffd91d57a18d5cd55baa/wt-status.c#L1713-L1715
            rebase_interactive_in_progress=false
            git_top_level="$(git rev-parse --show-toplevel)/.git"
            if [[ -d "${git_top_level}/rebase-merge" ]]; then
                if [[ -f "${git_top_level}/rebase-merge/interactive" ]]; then
                    rebase_interactive_in_progress=true
                fi
            fi

            # Display non-cached diff when there is an interactive rebase in
            # progress.
            if $rebase_interactive_in_progress; then
                echo "interactive rebase in progress. showing regular diff."

                # Display non-cached diff when available.
                if [[ ! -z "$(git diff)" ]]; then
                    git_diff_announced "${full_diff}" "${word_diff_mode}" diff
                else
                    git_diff_announced "${full_diff}" "${word_diff_mode}" diff --cached
                fi

            else
                # Display staged diff (cached) when available.
                result="$(git diff --cached)"
                if [[ ! -z "${result}" ]] && [[ "${result}" != "* Unmerged path"* ]]; then

                    # Include unstaged changes when the staged ones are pure deletions, since
                    # `git diff --cached` alone would hide the unstaged edits.
                    # `--diff-filter=d` drops deletions; empty means deletions only.
                    if [[ -z "$(git diff --cached --diff-filter=d)" ]]; then
                        git_diff_announced "${full_diff}" "${word_diff_mode}" diff HEAD
                    else
                        git_diff_announced "${full_diff}" "${word_diff_mode}" diff --cached
                    fi

                # Display current directory diff.
                elif [[ ! -z "$(git diff .)" ]]; then
                    git_diff_announced "${full_diff}" "${word_diff_mode}" diff .

                # Display diff.
                else
                    git_diff_announced "${full_diff}" "${word_diff_mode}" diff
                fi
            fi

        # Show the commit itself when the only argument looks like a git hash,
        # rendered the way `dfl` renders it.
        elif [[ $# == 1 ]] && looks_like_commit_hash "${1}"; then
            git_diff_commit "${full_diff}" "${word_diff_mode}" "${1}"

        # Arguments passed to `git diff'.
        else
            # Display staged diff (cached) when available.
            result="$(git diff --cached "$@")"
            if [[ ! -z "${result}" ]] && [[ "${result}" != "* Unmerged path"* ]]; then
                git_diff_announced "${full_diff}" "${word_diff_mode}" diff --cached "$@"
            else
                git_diff_announced "${full_diff}" "${word_diff_mode}" diff "$@"
            fi
        fi
    else
        if is_g; then
            p4 diff
        else
            \df "${@}"
        fi
    fi
}

rc_diff_unstaged() {
    # Show only the unstaged changes, which rc_diff hides whenever anything is
    # staged.
    clear

    # Pull the alias-level --full out of the arguments before any reach git.
    local full_diff=false
    local -a diff_args
    local arg
    for arg in "${@}"; do
        if [[ "${arg}" == "--full" ]]; then
            full_diff=true
        else
            diff_args+=("${arg}")
        fi
    done

    git_diff_announced "${full_diff}" "auto" diff "${diff_args[@]}"
}

rc_diff_all() {
    # Show staged, unstaged and untracked changes together, across the whole
    # repo, where rc_diff shows only the staged ones or only the current
    # directory's.
    clear

    # Pull the alias-level --full out of the arguments before any reach git.
    local full_diff=false
    local -a diff_args
    local arg
    for arg in "${@}"; do
        if [[ "${arg}" == "--full" ]]; then
            full_diff=true
        else
            diff_args+=("${arg}")
        fi
    done

    # Mark untracked files intent-to-add in a throwaway copy of the index, so
    # `git diff HEAD` lists them as new files while the real index stays as is.
    local scratch_index
    scratch_index="$(mktemp)"
    cp "$(git rev-parse --git-path index)" "${scratch_index}"
    (
        export GIT_INDEX_FILE="${scratch_index}"
        git add --intent-to-add -- ":/"
        git_diff_announced "${full_diff}" "auto" diff HEAD "${diff_args[@]}"
    )
    rm -f "${scratch_index}"
}

git_series_diff() {
    # Show commit N of the series a Claude commit menu queued, from any
    # directory. The menu writes /tmp/claude/<session_id>/series/<N> as a mode
    # line (staged or unstaged), the worktree path, then one path per line; the
    # newest file for N wins. DOT_STAR_SERIES_ROOT overrides /tmp/claude, so a
    # test reads only its own series.
    local commit_number="${1}"
    local series_root="${DOT_STAR_SERIES_ROOT:-/tmp/claude}"
    local series_file=""
    local candidate
    local mode
    local worktree
    local -a paths
    local series_path

    while IFS= read -r candidate; do
        if [[ -z "${series_file}" ]]; then
            series_file="${candidate}"
        elif [[ "${candidate}" -nt "${series_file}" ]]; then
            series_file="${candidate}"
        fi
    done < <(
        find \
            "${series_root}" \
            -mindepth 3 \
            -maxdepth 3 \
            -path "*/series/${commit_number}" \
            2>/dev/null
    )

    if [[ -z "${series_file}" ]]; then
        echo "No commit ${commit_number} in any queued series under ${series_root}." >&2
        return 1
    fi

    {
        IFS= read -r mode
        IFS= read -r worktree
        while IFS= read -r series_path; do
            paths+=("${series_path}")
        done
    } <"${series_file}"

    clear
    (
        cd "${worktree}" || exit 1
        if [[ "${mode}" == "staged" ]]; then
            git_diff_announced false "auto" diff --cached -- "${paths[@]}"
        else
            git_diff_announced false "auto" diff -- "${paths[@]}"
        fi
    )
}
alias c1="git_series_diff 1"
alias c2="git_series_diff 2"
alias c3="git_series_diff 3"
alias c4="git_series_diff 4"
alias c5="git_series_diff 5"
alias c6="git_series_diff 6"
alias c7="git_series_diff 7"
alias c8="git_series_diff 8"
alias c9="git_series_diff 9"

git_series_pick() {
    # Pick one subject per queued commit in side-by-side panes and copy the
    # reply. Reads the newest /tmp/claude/<session_id>/series unless given one.
    python3 "${HOME}/.dot-star/tools/version_control/pick_series_subjects.py" "${@}"
}
alias cpick="git_series_pick"

rc_fetch_tags() {
    git fetch --tags "$@"
}

rc_log() {
    git log --graph --pretty=format:"%C(red)%h%Creset -%C(magenta)%d%Creset %s %C(green)(%cr)%Creset %C(238)%an <%ae>%n%-b" "${@}"
}

rc_get_default_branch_name() {
    local ref="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)"
    echo "${ref#origin/}"
}

rc_checkout_default_branch() {
    branch_name_to_checkout="$(rc_get_default_branch_name)"
    git checkout "${branch_name_to_checkout}"
}

rc_merge() {
    if is_git; then
        git merge "$@"
    else
        \merge "$@"
    fi
}

rc_pull() {
    if [[ "${#}" -eq 0 ]]; then
        refspec="$(git rev-parse --abbrev-ref HEAD)"
        git pull "origin" "${refspec}"
    else
        git pull "$@"
    fi

    if [[ $? -ne 0 ]]; then
        echo -e "\ngit pull options: $(git remote show)"
    fi
}

rc_pull_with_rebase() {
    git pull --rebase "$@"
}

# Print where HEAD meets the local default branch when HEAD is off it,
# so a caller sees the unpushed default-branch commits a push would carry.
# Return 1 on the default branch itself, or without a remote.
rc_default_branch_base_under_head() {
    local default_branch="${1}"

    local head_branch
    head_branch="$(git symbolic-ref --short HEAD 2>/dev/null)"

    if [[ "${head_branch}" == "${default_branch}" ]]; then
        return 1
    elif ! git show-ref --verify --quiet "refs/heads/${default_branch}"; then
        return 1
    elif [[ -z "$(git remote)" ]]; then
        return 1
    fi

    git merge-base HEAD "${default_branch}"
}

# Record what `s` just showed (command line, checkout, HEAD) so `rc_push_guard`
# can tell whether the push follows that review. Keep it in shell variables,
# never a file, so another tab's `s` can't vouch for this one.
rc_push_guard_stamp() {
    DOTSTAR_STATUS_COMMAND_LINE="${DOTSTAR_COMMAND_LINE_COUNT:-}"
    DOTSTAR_STATUS_GIT_DIR="$(git rev-parse --absolute-git-dir 2>/dev/null)"
    DOTSTAR_STATUS_HEAD="$(git rev-parse HEAD 2>/dev/null)"
}

# Refuse a push that doesn't directly follow `s`, whose HEAD moved since (an
# agent promoting in between), or that would carry unpushed default-branch
# commits. Leave plain `git push` unchecked.
rc_push_guard() {
    local current_head

    # Skip the previous-command check where no preexec hook counts command
    # lines (bash, non-interactive shells); the HEAD check below still runs.
    if [[ -n "${DOTSTAR_COMMAND_LINE_COUNT:-}" ]]; then
        if [[ "${DOTSTAR_STATUS_COMMAND_LINE:-}" != "$((DOTSTAR_COMMAND_LINE_COUNT - 1))" ]]; then
            echo -e "🛑 \033[1;31mError:\033[0m refusing to push; run \`s\` right before \`pus\` to review what it ships"
            return 1
        fi
    fi

    if [[ "$(git rev-parse --absolute-git-dir)" != "${DOTSTAR_STATUS_GIT_DIR:-}" ]]; then
        echo -e "🛑 \033[1;31mError:\033[0m refusing to push; no \`s\` review of this checkout in this shell; run \`s\` first"
        return 1
    fi

    current_head="$(git rev-parse HEAD)"
    if [[ "${current_head}" != "${DOTSTAR_STATUS_HEAD}" ]]; then
        echo -e "🛑 \033[1;31mERROR:\033[0m Refusing to push as HEAD has moved since the last \`s\`"
        echo "    New commits added since:"
        git --no-pager log --format='        %C(auto)%h%d %s' "${DOTSTAR_STATUS_HEAD}..${current_head}"
        echo "    Run \`s\` again to review them"
        return 1
    fi

    # Refuse while unpushed default-branch commits sit under HEAD: the push
    # would ship them too, and a push from that branch is where they get their
    # own review.
    local default_branch
    local default_branch_base
    local default_branch_upstream
    local riders
    if ! default_branch="$(git_default_branch .)"; then
        return 0
    elif default_branch_base="$(rc_default_branch_base_under_head "${default_branch}")"; then
        riders="$(git rev-list --count "${default_branch_base}" --not --remotes)"
        if [[ "${riders}" -gt 0 ]]; then
            echo -e "🛑 \033[1;31mERROR:\033[0m Refusing to push as HEAD carries unpushed ${default_branch} commits"
            git --no-pager log --format='        %C(auto)%h%d %s' "${default_branch_base}" --not --remotes

            # Name the default branch's own upstream, since the remote isn't always `origin`.
            default_branch_upstream="$(git rev-parse --abbrev-ref "${default_branch}@{upstream}" 2>/dev/null)"
            if [[ -n "${default_branch_upstream}" ]]; then
                echo "    Drop them from this branch: git rebase --onto ${default_branch_upstream} ${default_branch}"
                echo "    Or push local ${default_branch} to the remote first"
            else
                echo "    Push local ${default_branch} to the remote first"
            fi
            return 1
        fi
    fi
}

# Return 0 when <remote>'s <branch> holds commits the reviewed HEAD lacks, read
# from git's state, not the rejection text. Return 1 when the fetch fails,
# keeping the plain failure hint.
rc_push_remote_is_ahead() {
    local remote="${1}"
    local branch="${2}"

    # Silence the fetch, since the failed push already printed the real error.
    if ! git fetch --quiet "${remote}" "${branch}" 2>/dev/null; then
        return 1
    elif git merge-base --is-ancestor FETCH_HEAD "${DOTSTAR_STATUS_HEAD}"; then
        return 1
    fi

    return 0
}

# Rebase onto <remote>'s <branch> after a rejected push, never pushing again:
# the rebase moves HEAD, so the result needs its own `s` review first.
rc_push_rebase_onto_remote() {
    local remote="${1}"
    local branch="${2}"
    local incoming
    local noun
    local stash

    # List what the rebase pulls in, so the next `s` review isn't the first sight of it.
    incoming="$(git rev-list --count HEAD..FETCH_HEAD)"
    if [[ "${incoming}" -eq 1 ]]; then
        noun="commit"
    else
        noun="commits"
    fi

    echo
    echo -e "Remote \"${remote}\" has \033[1;36m${incoming}\033[0m incoming ${noun}:"
    git --no-pager log --format='    %C(auto)%h %s' HEAD..FETCH_HEAD

    # Set uncommitted edits aside under their own hash, since `git pull --rebase`
    # refuses a dirty tree and the shared stash stack's top may be another checkout's.
    stash="$(git stash create)"
    if [[ -n "${stash}" ]]; then
        git stash store \
            --message="pus: edits set aside to rebase onto ${remote}/${branch}" \
            "${stash}"
        git reset \
            --hard \
            --quiet
        echo "Stashed uncommitted edits as ${stash}"
    fi

    echo "Rebasing onto ${remote}/${branch}..."
    git_pull_rebase "${remote}" "${branch}"

    # Judge the rebase by whether the remote tip now sits under HEAD, since the
    # helper's pipe hides git's exit status. Check for a stopped rebase first: its
    # HEAD already sits on the remote tip.
    if rc_push_is_rebasing; then
        rc_push_report_rebase_conflict "${remote}" "${branch}" "${stash}"
    elif ! git merge-base --is-ancestor FETCH_HEAD HEAD; then
        rc_push_report_unfinished_rebase "${remote}" "${branch}" "${stash}"
    elif [[ -z "${stash}" ]]; then
        echo -e "\033[1;32mRebased\033[0m onto ${remote}/${branch}"
        echo -e "\033[30;43mNext steps:\033[0m run \`s\` and then \`pus\` again"
    elif rc_push_restore_stash "${stash}"; then
        echo -e "\033[1;32mRebased\033[0m onto ${remote}/${branch}"
        echo -e "\033[30;43mNext steps:\033[0m run \`s\` and then \`pus\` again"
    else
        rc_push_report_stash_conflict "${remote}" "${branch}" "${stash}"
    fi
}

rc_push_report_unfinished_rebase() {
    local remote="${1}"
    local branch="${2}"
    local stash="${3}"

    echo -e "\033[1;31mERROR:\033[0m Rebase onto ${remote}/${branch} didn't finish; resolve it, then run \`s\` and \`pus\` again"

    # Put the edits straight back, since a rebase that never started left the tree as it was.
    if [[ -z "${stash}" ]]; then
        return
    elif ! rc_push_restore_stash "${stash}"; then
        echo "    Your uncommitted edits are still stashed as ${stash}"
    fi
}

# Return 0 when a rebase stopped partway, waiting on a conflict.
rc_push_is_rebasing() {
    if [[ -d "$(git rev-parse --git-path rebase-merge)" ]]; then
        return 0
    elif [[ -d "$(git rev-parse --git-path rebase-apply)" ]]; then
        return 0
    fi

    return 1
}

# Return 0 when no tracked file differs from HEAD.
rc_push_tree_is_clean() {
    local changes

    changes="$(
        git status \
            --porcelain \
            --untracked-files=no
    )"
    if [[ -n "${changes}" ]]; then
        return 1
    fi

    return 0
}

# Drop the stash entry holding <stash>, found by hash rather than by position,
# since another checkout may have pushed onto the shared stack meanwhile.
rc_push_drop_stash() {
    local stash="${1}"
    local entry
    local hash

    while read -r entry hash; do
        if [[ "${hash}" == "${stash}" ]]; then
            git stash drop --quiet "${entry}"
            return 0
        fi
    done < <(git stash list --format='%gd %H')

    return 1
}

# Apply <stash> and drop it, keeping staged edits staged. Return 1 on a conflict,
# leaving the stash entry in place so the edits stay recoverable.
rc_push_restore_stash() {
    local stash="${1}"

    # Silence a refused index rebuild, since the plain apply below takes over.
    if git stash apply \
        --index \
        --quiet \
        "${stash}" 2>/dev/null; then
        rc_push_drop_stash "${stash}"
        return 0
    elif ! rc_push_tree_is_clean; then
        return 1
    fi

    # Fall back to a plain apply, unstaging the edits, when the index can't be rebuilt.
    if git stash apply --quiet "${stash}"; then
        rc_push_drop_stash "${stash}"
        return 0
    fi

    return 1
}

# Return 0 when a Claude session can take over this terminal: never inside
# Claude's own tool calls, where an interactive session would hang.
rc_push_can_launch_claude() {
    if [[ -n "${CLAUDECODE:-}" ]]; then
        return 1
    elif [[ ! -t 0 ]]; then
        return 1
    elif [[ ! -t 1 ]]; then
        return 1
    fi

    return 0
}

# Open a Claude session preloaded with <prompt>, or print the command to open one
# where this terminal can't host it. Keep <prompt> free of single quotes, so the
# printed command pastes as is.
rc_push_hand_conflict_to_claude() {
    local prompt="${1}"

    if rc_push_can_launch_claude; then
        echo "Opening a Claude session to resolve it..."
        claude "${prompt}"
    else
        echo "    Hand it to Claude with:"
        echo "    claude '${prompt}'"
    fi
}

rc_push_report_rebase_conflict() {
    local remote="${1}"
    local branch="${2}"
    local stash="${3}"
    local prompt

    echo -e "\033[1;31mERROR:\033[0m Rebase onto ${remote}/${branch} stopped on a conflict; resolve it, then run \`s\` and \`pus\` again"
    prompt="\`pus\` rebased my branch onto ${remote}/${branch} and the rebase stopped on a conflict. Resolve it and finish with \`git rebase --continue\`. Leave the result unpushed."
    if [[ -n "${stash}" ]]; then
        echo "    Your uncommitted edits are stashed as ${stash}"
        prompt+=" Once the rebase is done, restore my uncommitted edits with \`git stash apply --index ${stash}\` and drop that stash entry, found by its hash in \`git stash list --format=\"%gd %H\"\`."
    fi

    rc_push_hand_conflict_to_claude "${prompt}"
}

rc_push_report_stash_conflict() {
    local remote="${1}"
    local branch="${2}"
    local stash="${3}"
    local conflicted
    local prompt

    conflicted="$(
        git diff \
            --name-only \
            --diff-filter=U |
            tr '\n' ' '
    )"
    conflicted="${conflicted% }"
    echo -e "\033[1;31mERROR:\033[0m Rebased onto ${remote}/${branch}, but your uncommitted edits conflict with it; they stay stashed as ${stash}"
    prompt="I just popped a stash that conflicted: \`pus\` rebased my branch onto ${remote}/${branch}, then restoring my uncommitted edits (stash ${stash}) conflicted in: ${conflicted}. Resolve the conflicts, keeping my edits uncommitted, then drop that stash entry, found by its hash in \`git stash list --format=\"%gd %H\"\`. Leave everything uncommitted and unpushed."

    rc_push_hand_conflict_to_claude "${prompt}"
}

# Return 0 when every remote commit the reviewed HEAD lacks has a patch-identical
# copy in HEAD, the trace a local rebase leaves on a branch pushed before it.
rc_push_remote_was_rewritten() {
    local commit
    local unmatched

    unmatched="$(
        git rev-list \
            --cherry-pick \
            --right-only \
            "${DOTSTAR_STATUS_HEAD}...FETCH_HEAD"
    )"
    if [[ -n "${unmatched}" ]]; then
        return 1
    fi

    # Count an empty remote commit as unmatched: every empty commit shares one
    # patch id, so its match in HEAD proves nothing.
    for commit in $(git rev-list "${DOTSTAR_STATUS_HEAD}..FETCH_HEAD"); do
        if git diff-tree --quiet "${commit}^" "${commit}"; then
            return 1
        fi
    done

    return 0
}

# Print the patch id of each commit read from stdin, one per line. Print none
# for an empty commit or a merge, so neither vouches for another.
rc_push_patch_ids() {
    git diff-tree \
        --stdin \
        --root \
        -p |
        git patch-id --stable |
        cut \
            -d ' ' \
            -f 1
}

# Print the force-push lease flag for <local branch> onto <remote>'s <remote
# branch>, pinned to the tip fetched now. Refuse a tip carrying a commit the
# branch never held, matched by patch id.
rc_push_pinned_lease() {
    local remote="${1}"
    local remote_branch="${2}"
    local local_branch="${3}"
    local commit
    local default_branch
    local held_patch_ids
    local merged_tip=""
    local patch_id
    local remote_only
    local remote_tip
    local unheld=""

    # Expect the branch absent when the fetch finds none: a lost connection fails the push anyway.
    if ! git fetch --quiet "${remote}" "refs/heads/${remote_branch}" 2>/dev/null; then
        echo "--force-with-lease=refs/heads/${remote_branch}:"
        return 0
    fi

    remote_tip="$(git rev-parse FETCH_HEAD)"

    # Count the remote default branch's commits as held when pushing elsewhere:
    # a job rebasing the branch onto it brings them along, and they stay there.
    default_branch="$(git_default_branch .)"
    if [[ -z "${default_branch}" ]]; then
        merged_tip=""
    elif [[ "${default_branch}" == "${remote_branch}" ]]; then
        merged_tip=""
    elif git fetch --quiet "${remote}" "refs/heads/${default_branch}" 2>/dev/null; then
        merged_tip="$(git rev-parse FETCH_HEAD)"
    fi

    # List the remote commits that neither HEAD nor any past tip of the branch reaches.
    remote_only="$(
        {
            echo "${remote_tip}"
            echo "^${DOTSTAR_STATUS_HEAD}"
            git reflog show --format='^%H' "refs/heads/${local_branch}" 2>/dev/null
            if [[ -n "${merged_tip}" ]]; then
                echo "^${merged_tip}"
            fi
        } |
            git rev-list --stdin
    )"
    if [[ -z "${remote_only}" ]]; then
        echo "--force-with-lease=refs/heads/${remote_branch}:${remote_tip}"
        return 0
    fi

    held_patch_ids="$(
        {
            echo "${DOTSTAR_STATUS_HEAD}"
            git reflog show --format='%H' "refs/heads/${local_branch}" 2>/dev/null
            echo "^${remote_tip}"
        } |
            git rev-list --stdin |
            rc_push_patch_ids
    )"
    for commit in $(echo "${remote_only}"); do
        patch_id="$(echo "${commit}" | rc_push_patch_ids)"
        if [[ -z "${patch_id}" ]]; then
            unheld+="${commit}"$'\n'
        elif ! grep \
            --fixed-strings \
            --line-regexp \
            --quiet \
            "${patch_id}" <<<"${held_patch_ids}"; then
            unheld+="${commit}"$'\n'
        fi
    done

    if [[ -n "${unheld}" ]]; then
        echo -e "\033[1;31mERROR:\033[0m Refusing to force push; remote \"${remote}\" holds commits this branch never had:" >&2
        echo "${unheld}" |
            git --no-pager log \
                --stdin \
                --no-walk \
                --format='    %C(auto)%h %s' >&2
        echo "    Pick them up with \`git cherry-pick\`, then run \`s\` and \`pus --force\` again" >&2
        echo "    Or drop them on purpose with plain \`git push --force\`" >&2
        return 1
    fi

    echo "Replacing remote copies of commits this branch already had:" >&2
    echo "${remote_only}" |
        git --no-pager log \
            --stdin \
            --no-walk \
            --format='    %C(auto)%h %s' >&2
    echo "--force-with-lease=refs/heads/${remote_branch}:${remote_tip}"
}

# Point at a lease push after a local rebase, never rebasing onto the remote:
# replaying HEAD onto its own older copy drops the branch's commits as duplicates
# and keeps only what the local rebase pulled in under them.
rc_push_suggest_force() {
    local remote="${1}"
    local branch="${2}"

    echo
    echo -e "Remote \"${remote}\" holds an older copy of this branch; HEAD already has every commit on it:"
    git --no-pager log --format='    %C(auto)%h %s' "${DOTSTAR_STATUS_HEAD}..FETCH_HEAD"
    echo -e "Skipping the rebase onto ${remote}/${branch}; push over it with \`pus --force\`, which pushes with a lease"
}

# Run the repo's own after-push step (a deploy prompt, say), since git has no
# post-push hook. Return its status, so `rc_push_and_quit` keeps a failed
# deploy on screen.
rc_push_run_post_git_push_hook() {
    local hook
    hook="$(git rev-parse --show-toplevel)/hooks/post_git_push.sh"
    if [[ ! -x "${hook}" ]]; then
        return 0
    fi

    echo
    "${hook}"
}

rc_push() {
    local push_status

    rc_push_to_remote "$@"
    push_status="${?}"
    if [[ "${push_status}" -ne 0 ]]; then
        return "${push_status}"
    fi

    rc_push_run_post_git_push_hook
}

rc_push_to_remote() {
    local current_branch
    local lease
    local push_remote
    local push_status

    if ! rc_push_guard; then
        return 1
    fi

    # Swap every force flag for a lease pinned at push time, so a force push
    # refuses to overwrite remote commits this branch never held.
    local args=()
    local arg
    local force_push="false"
    for arg in "$@"; do
        if [[ "${arg}" == "--force" ]]; then
            force_push="true"
        elif [[ "${arg}" == "-f" ]]; then
            force_push="true"
        elif [[ "${arg}" == "--force-with-lease" ]]; then
            force_push="true"
        else
            args+=("${arg}")
        fi
    done
    set -- ${args[@]+"${args[@]}"}

    current_branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"

    # Route every worktree branch by the per-machine DOTSTAR_WORKTREE_PUSH,
    # pushing the HEAD `s` stamped so a later promote can't ship unreviewed:
    #    worktree-fix-login-redirect  ->  git push origin <s HEAD>:refs/heads/master             (default-branch)
    #    worktree-asmith+add-login    ->  git push origin <s HEAD>:refs/heads/asmith/add-login  (pr-branch)
    # Default to pr-branch, where an existing upstream wins over the derived name.
    if [[ "${current_branch}" == worktree-* ]]; then
        local worktree_push="${DOTSTAR_WORKTREE_PUSH:-pr-branch}"
        if [[ "${worktree_push}" == "default-branch" ]]; then
            local main_checkout
            local default_branch
            main_checkout="$(git worktree list | awk 'NR==1 {print $1}')"
            default_branch="$(git_default_branch "${main_checkout}")"
            if [[ -z "${default_branch}" ]]; then
                echo "could not determine the default branch to push to"
                return 1
            fi

            if [[ "${force_push}" == "true" ]]; then
                if ! lease="$(rc_push_pinned_lease "origin" "${default_branch}" "${current_branch}")"; then
                    return 1
                fi
            fi

            git push origin "${DOTSTAR_STATUS_HEAD}:refs/heads/${default_branch}" ${lease:+"${lease}"} "$@"
            push_status="${?}"

            # Rebase onto the default branch when it moved, in place of the failure hint below.
            if [[ "${push_status}" -eq 0 ]]; then
                return 0
            elif rc_push_remote_is_ahead origin "${default_branch}"; then
                rc_push_rebase_onto_remote origin "${default_branch}"
                return "${push_status}"
            fi
        else
            # Prefer the branch's existing upstream so repeated pushes update
            # the same remote branch (and its PR) instead of forking a new
            # <slug>. Derive <slug> only when no upstream is set yet.
            local default_branch
            local remote_branch
            local upstream
            upstream="$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)"
            default_branch="$(git_default_branch .)"

            # Refuse an upstream on the default branch, which `git checkout -B
            # <branch> origin/<default>` sets on its own. Pushing there would
            # land the work without its pull request.
            if [[ "${upstream}" == "origin/${default_branch}" ]]; then
                echo -e "🛑 \033[1;31mError:\033[0m upstream \"${upstream}\" is the default branch; refusing to push \"${current_branch}\" onto it"
                echo "push once with: git push --set-upstream origin HEAD:refs/heads/<branch>"
                return 1
            elif [[ -n "${upstream}" ]]; then
                remote_branch="${upstream#*/}"
            else
                remote_branch="${current_branch#worktree-}"

                # Refuse to guess a target from a name lacking the owner+slug
                # form. A guess forks a stray remote branch beside the PR's.
                if [[ "${remote_branch}" != *+* ]]; then
                    echo "no upstream set and '${current_branch}' names no owner+slug target"
                    echo "push once with: git push --set-upstream origin HEAD:refs/heads/<branch>"
                    return 1
                fi

                remote_branch="${remote_branch/+//}"
            fi

            # Track the remote branch by hand: `-u` sets no upstream when the
            # source is a raw hash rather than HEAD.
            if [[ "${force_push}" == "true" ]]; then
                if ! lease="$(rc_push_pinned_lease "origin" "${remote_branch}" "${current_branch}")"; then
                    return 1
                fi
            fi

            git push origin "${DOTSTAR_STATUS_HEAD}:refs/heads/${remote_branch}" ${lease:+"${lease}"} "$@"
            push_status="${?}"
            if [[ "${push_status}" -eq 0 ]]; then
                git branch --set-upstream-to="origin/${remote_branch}"
            fi
        fi

        # Return the push's own status; the hint's `if` would mask a failure.
        if [[ "${push_status}" -ne 0 ]]; then
            echo -e "\ngit push options: $(git remote show)"
        fi

        return "${push_status}"
    fi

    # Push the HEAD `s` stamped, not a fresh lookup, so a merge landing after the
    # guard can't ship. Accept only shapes pushing the current branch under its
    # own name: none, <remote>, or <remote> <current branch>.
    if [[ "${current_branch}" == "HEAD" ]]; then
        echo -e "🛑 \033[1;31mError:\033[0m refusing to push a detached HEAD; use plain \`git push\`"
        return 1
    elif [[ "$#" -eq 0 ]]; then
        push_remote="$(git for-each-ref --format='%(push:remotename)' "refs/heads/${current_branch}")"

        # Require naming a remote called public, so publishing is always typed
        # out rather than inherited from the branch's tracking config.
        if [[ "${push_remote}" == "public" ]]; then
            echo -e "🛑 \033[1;31mError:\033[0m refusing to push to \"public\" by default; name it: pus public"
            return 1
        fi
    elif [[ "$#" -eq 1 ]]; then
        push_remote="$1"
    elif [[ "$#" -eq 2 ]]; then
        if [[ "$2" != "${current_branch}" ]]; then
            echo -e "🛑 \033[1;31mError:\033[0m refusing to push \"$2\"; \`s\` reviewed \"${current_branch}\"; use plain \`git push\`"
            return 1
        fi
        push_remote="$1"
    else
        echo "usage: pus [--force] [<remote> [${current_branch}]]; use plain \`git push\` for anything else"
        return 1
    fi

    if [[ -z "${push_remote}" ]]; then
        echo "no push remote configured for '${current_branch}'; name one: pus <remote>"
        echo -e "\ngit push options: $(git remote show)"
        return 1
    elif ! git remote get-url "${push_remote}" >/dev/null 2>&1; then
        echo "no remote named '${push_remote}'; use plain \`git push\` for flags and refspecs"
        echo -e "\ngit push options: $(git remote show)"
        return 1
    fi

    if [[ "${force_push}" == "true" ]]; then
        if ! lease="$(rc_push_pinned_lease "${push_remote}" "${current_branch}" "${current_branch}")"; then
            return 1
        fi
    fi

    git push "${push_remote}" "${DOTSTAR_STATUS_HEAD}:refs/heads/${current_branch}" ${lease:+"${lease}"}
    push_status="${?}"
    if [[ "${push_status}" -eq 0 ]]; then
        return 0
    elif rc_push_remote_is_ahead "${push_remote}" "${current_branch}"; then
        if rc_push_remote_was_rewritten; then
            rc_push_suggest_force "${push_remote}" "${current_branch}"
        else
            rc_push_rebase_onto_remote "${push_remote}" "${current_branch}"
        fi
    else
        echo -e "\ngit push options: $(git remote show)"
    fi

    return "${push_status}"
}

rc_push_and_quit() {
    # Quit only after a clean push, so a failed push stays on screen.
    rc_push "$@" && quit
}

git_worktree_list_sorted() {
    # Emit linked worktrees as TSV, sorted by HEAD mtime descending. Columns:
    #   mtime \t entry \t sha \t branch_kept \t name \t rel
    # <rel> reads "X units ago". Excludes the main checkout. branch_kept is
    # empty when the branch matches the auto-generated `worktree-<name>`
    # convention.
    # Used by rc_status's `s` summary and git_worktree_cd's `wt` picker so
    # their row order and numbering line up.
    # Rank by HEAD's mtime, which captures creation, commits, and HEAD-moving
    # checkouts; not unstaged edits. The committer date of the HEAD sha is
    # misleading for worktrees parked at another branch's tip (e.g. a fresh
    # worktree at master's tip would show master's last-commit age instead of
    # the worktree's own age).
    # Keep the per-worktree loop free of subprocesses: a repo with dozens of
    # worktrees runs it on every `s`, and one fork per row dominated the cost.
    # One `stat` covers every HEAD file and awk joins the mtimes back on.
    # Usage:
    #   $ git_worktree_list_sorted

    local entry
    local sha
    local branch
    local name
    local gitdir
    local head_file
    local branch_kept
    local rows=""
    local -a head_files=()

    # Read porcelain output, not the human listing, which splits "(detached
    # HEAD)" and paths on their spaces. Skip the first record, the main checkout.
    while IFS=$'\t' read -r entry sha branch; do
        name="${entry##*/}"

        # Resolve HEAD through the worktree's `.git` pointer file with a builtin
        # read; asking git costs a process per worktree. Resolve a relative
        # pointer (`--relative-paths`) against the worktree.
        head_file=""
        if [[ -f "${entry}/.git" ]]; then
            read -r gitdir <"${entry}/.git"
            gitdir="${gitdir#gitdir: }"
            if [[ "${gitdir}" != /* ]]; then
                gitdir="${entry}/${gitdir}"
            fi
            head_file="${gitdir}/HEAD"
        fi

        # Drop a HEAD that isn't there (a prunable worktree whose directory is
        # gone) so `stat` sees only readable paths. Its row still prints, with
        # an empty mtime and age, the way an unreadable HEAD always has.
        if [[ ! -e "${head_file}" ]]; then
            head_file=""
        fi

        if [[ -n "${head_file}" ]]; then
            head_files+=("${head_file}")
        fi

        branch_kept=""
        if [[ "${branch}" != "[worktree-${name}]" ]]; then
            branch_kept="${branch}"
        fi

        rows+="${entry}"$'\t'"${sha}"$'\t'"${branch_kept}"$'\t'"${name}"$'\t'"${head_file}"$'\n'
    done < <(
        git worktree list --porcelain |
            awk '
                /^worktree / { sub(/^worktree /, ""); entry = $0; branch = "" }
                /^HEAD / { sha = substr($2, 1, 7) }
                /^branch / { sub(/^branch refs\/heads\//, ""); branch = "[" $0 "]" }
                /^detached$/ { branch = "(detached HEAD)" }
                /^$/ { if (++records > 1) print entry "\t" sha "\t" branch }
            '
    )

    if [[ -z "${rows}" ]]; then
        return 0
    fi

    # Stat every HEAD file in one call: "<mtime> <path>" per line.
    local mtimes=""
    if [[ "${#head_files[@]}" -gt 0 ]]; then
        if [[ "${OSTYPE}" == "darwin"* ]]; then
            # On macOS, call /usr/bin/stat directly: homebrew's GNU stat may
            # shadow BSD stat on PATH and `stat -f` means "filesystem info"
            # there, not mtime.
            mtimes="$(/usr/bin/stat -f '%m %N' "${head_files[@]}" 2>/dev/null)"
        else
            mtimes="$(stat -c '%Y %n' "${head_files[@]}" 2>/dev/null)"
        fi
    fi

    # Absolute path: zsh's PATH lookup gets confused inside a nested $(...)
    # once dot-star aliases load. Let a test pin the clock through
    # WORKTREE_LIST_NOW, so ages a second shy of a tier boundary can't tick over.
    local now
    now="${WORKTREE_LIST_NOW:-$(/bin/date +%s)}"

    awk \
        -F'\t' \
        -v now="${now}" \
        "$(relative_age_awk)"'
            # Index the first file, `stat`s output, by path. Split on the first
            # space only: a path may hold spaces of its own, an mtime cannot.
            NR == FNR {
                pos = index($0, " ")
                if (pos > 0) {
                    mtime[substr($0, pos + 1)] = substr($0, 1, pos - 1)
                }
                next
            }

            {
                entry = $1; sha = $2; branch_kept = $3; name = $4; head_file = $5
                mt = ""
                rel = ""
                if (head_file != "" && (head_file in mtime)) {
                    mt = mtime[head_file]
                    rel = relative_age(mt)
                }
                printf "%s\t%s\t%s\t%s\t%s\t%s\n", mt, entry, sha, branch_kept, name, rel
            }
        ' \
        <(printf '%s\n' "${mtimes}") \
        <(printf '%s' "${rows}") |
        sort -t $'\t' -k1,1 -rn
}

relative_age_awk() {
    # Emit the awk source for `relative_age`, spelling an mtime as "X units ago"
    # against the awk variable `now`. Concatenate it ahead of an awk program so
    # every listing that shows an age words it the same way:
    #   awk -v now="$(/bin/date +%s)" "$(relative_age_awk)"'{ print relative_age($1) }'

    cat <<'AWK'
        # Spell an mtime as "X units ago", the way `git log --relative-date`
        # reads. Truncate toward zero, so 90 minutes reads "1 hour ago".
        function relative_age(mtime,    diff, value, unit) {
            diff = now - mtime
            if (diff < 60) {
                value = diff
                unit = "second"
            } else if (diff < 3600) {
                value = int(diff / 60)
                unit = "minute"
            } else if (diff < 86400) {
                value = int(diff / 3600)
                unit = "hour"
            } else if (diff < 604800) {
                value = int(diff / 86400)
                unit = "day"
            } else if (diff < 2592000) {
                value = int(diff / 604800)
                unit = "week"
            } else if (diff < 31536000) {
                value = int(diff / 2592000)
                unit = "month"
            } else {
                value = int(diff / 31536000)
                unit = "year"
            }

            if (value == 1) {
                return value " " unit " ago"
            }
            return value " " unit "s ago"
        }
AWK
}

relative_age_color_awk() {
    # Emit the awk source for `age_color`, mapping a relative age like
    # "47 seconds ago" to the ANSI escape its recency tier prints in.
    # Concatenate it ahead of an awk program so every listing that shows an age
    # agrees on what recent looks like:
    #   awk "$(relative_age_color_awk)"'{ print age_color($1) }'

    cat <<'AWK'
        # Paint a seconds-old age white on a dark green background so
        # something touched moments ago pops out of its column. Tint an age
        # still measured in minutes or hours green so it reads as coming from
        # the current session. Leave anything older to the caller's own
        # resting color.
        function age_color(rel) {
            if (rel ~ /second/) {
                return "\033[38;5;231;48;5;22m"
            } else if (rel ~ /minute/ || rel ~ /hour/) {
                return "\033[38;5;78m"
            }
            return ""
        }
AWK
}

git_worktree_list_triage() {
    # Emit the evidence for deciding whether to pick a worktree back up, leave
    # it parked or tear it down, as TSV rows for the worktree paths on stdin:
    #   entry \t ahead \t dirty \t parked \t objective
    # <ahead> is empty when unknown (detached HEAD, no default branch), so the
    # caller never reads a worktree with lost commits as having nothing to lose.
    # Usage:
    #   $ echo "<worktree-path>" | git_worktree_list_triage

    # Call `command git` and `command cat` throughout: the `git` and `cat`
    # aliases fork a stderr filter or `bat` per call, and `s` pays that on
    # every lookup here.
    local entries
    entries="$(command cat)"
    if [[ -z "${entries}" ]]; then
        return 0
    fi

    local main_checkout
    main_checkout="$(command git worktree list | awk 'NR==1 {print $1}')"

    local default_branch
    default_branch="$(git_default_branch "${main_checkout}")"

    local -a stat_mtime=(stat -c '%Y %n')
    if [[ "${OSTYPE}" == "darwin"* ]]; then
        # Call BSD stat directly, as `git_worktree_list_sorted` does.
        stat_mtime=(/usr/bin/stat -f '%m %N')
    fi

    # Run the lookups at once as awk's process-substitution inputs, which all
    # start when awk does, so the `git status` fan-out overlaps the rest.
    awk \
        -F'\t' \
        '
            FILENAME == ARGV[1] {
                ahead[$1] = $2
                next
            }
            FILENAME == ARGV[2] {
                dirty[$1] = $2
                next
            }
            FILENAME == ARGV[3] {
                parked[$0] = 1
                next
            }
            FILENAME == ARGV[4] {
                # Read "<mtime> <marker-path>", then the worktree path inside the
                # marker and the objective beside it.
                marker = substr($0, index($0, " ") + 1)
                if (marker == "" || (getline worktree < marker) <= 0) {
                    next
                }
                close(marker)
                objective_file = marker
                sub(/\/worktree$/, "/objective", objective_file)
                if ((getline line < objective_file) > 0) {
                    gsub(/\t/, " ", line)
                    objective[worktree] = line
                }
                close(objective_file)
                next
            }
            $0 != "" {
                entry = $0
                name = entry
                sub(/.*\//, "", name)

                # Keep only the ahead count from "<ahead> <behind>".
                a = ""
                if (entry in ahead) {
                    a = ahead[entry]
                    sub(/ .*/, "", a)
                }

                printf "%s\t%s\t%s\t%s\t%s\n", entry, a, dirty[entry], ((name in parked) ? 1 : 0), objective[entry]
            }
        ' \
        <(
            # Count commits not yet on the default branch for every worktree in
            # one call, keyed by the path the branch is checked out at.
            if [[ -n "${default_branch}" ]]; then
                command git for-each-ref \
                    --format="%(worktreepath)%09%(ahead-behind:${default_branch})" \
                    refs/heads/
            fi
        ) \
        <(
            # Run one `git status` per worktree in parallel, since dirty state
            # has no single-call form. Skip the runtime permissions file Claude
            # Code writes, the way `wtd` does, so it alone never reads as work.
            printf '%s\n' "${entries}" |
                xargs \
                    -I{} \
                    -P 8 \
                    sh -c '
                        count="$(git -C "$1" status --porcelain --untracked-files=all 2>/dev/null | awk "\$0 != \"?? .claude/settings.local.json\"" | wc -l | tr -d " ")"
                        printf "%s\t%s\n" "$1" "${count}"
                    ' _ {}
        ) \
        <(
            # List worktree names whose changes a `/try` parked in the stash of
            # the main checkout, where the worktree itself reads clean.
            command git -C "${main_checkout}" stash list --format="%gs" | awk '
                match($0, /try:wt-source:/) {
                    print substr($0, RSTART + RLENGTH)
                }
            '
        ) \
        <(
            # Map each worktree to the objective of its Claude session through the
            # session dirs `claude_session_dir.inc.sh` names. Feed the markers
            # oldest first so the newest session wins when a worktree name was
            # reused.
            find \
                /tmp/claude \
                -mindepth 2 \
                -maxdepth 2 \
                -name worktree \
                -type f \
                -exec "${stat_mtime[@]}" {} + \
                2>/dev/null |
                command sort -n
        ) \
        <(printf '%s\n' "${entries}")
}

git_worktree_list_rows() {
    # Render `git_worktree_list_sorted`'s TSV rows, read from stdin, as table
    # lines keyed by worktree path
    # ("<path>\t<lead>\t<hash>\t<rest>\t<rest without objective>\t<objective>"),
    # unindented and without a header. Split each line where its hash and its
    # age start, so a caller can line both up with its own columns, and offer
    # the objective apart for a caller to print elsewhere. Show at most the
    # given number of rows; 0 shows every row.
    # Used by `git_worktree_list_render`, which adds the header and indent, and
    # by `s`, which nests each row under its Claude session.
    # Usage:
    #   $ git_worktree_list_sorted | git_worktree_list_rows 10

    local max_rows="${1}"

    local rows
    rows="$(cat)"

    # Show basenames oldest first, so [1] (newest) sits by the prompt, and drop
    # a branch column matching `worktree-<name>`:
    #     [3] old-spike         1234567 (3 weeks ago)                 safe to remove  Try export idea
    #     [2] custom-checkout   abc1234 (2 days ago)   [feature/foo]  2 unlanded      Add checkout flow
    #     [1] pretty-tail-glow  e762c60 (1 day ago)                   1 uncommitted
    # Gather triage for visible rows only, since each costs a `git status`.
    local triage
    triage="$(
        echo "${rows}" |
            awk -F'\t' -v max_rows="${max_rows}" 'max_rows == 0 || NR <= max_rows { print $2 }' |
            git_worktree_list_triage
    )"

    # Read the clock a test may pin, as `git_worktree_list_sorted` does.
    local now
    now="${WORKTREE_LIST_NOW:-$(/bin/date +%s)}"

    awk \
        -F'\t' \
        -v max_rows="${max_rows}" \
        -v now="${now}" \
        "$(relative_age_color_awk)"'
            # Index the triage rows by worktree path.
            NR == FNR {
                if ($0 != "") {
                    t_ahead[$1] = $2
                    t_dirty[$1] = $3
                    t_parked[$1] = $4
                    t_objective[$1] = $5
                }
                next
            }

            # Spell out what a worktree still holds, or "safe to remove" when
            # tearing it down loses no work.
            function verdict(entry, mt,    v) {
                v = ""
                if (t_ahead[entry] > 0) {
                    v = t_ahead[entry] " unlanded"
                }
                if (t_dirty[entry] > 0) {
                    v = v (v == "" ? "" : ", ") t_dirty[entry] " uncommitted"
                }
                if (t_parked[entry] == 1) {
                    v = v (v == "" ? "" : ", ") "parked in /try"
                }

                # Hold back the all-clear while the worktree is under a day old
                # (a session may still be starting work in it) or its commits
                # cannot be counted.
                if (v != "") {
                    return v
                } else if (t_ahead[entry] == "") {
                    return ""
                } else if (mt == "" || now - mt < 86400) {
                    return ""
                }
                return "safe to remove"
            }

            # Assemble a row from its age onward: age, kept branch, verdict
            # and objective. Right-pad each column to its widest only when a
            # later column follows, so columns line up without trailing spaces.
            function row_tail(color, rel, branch_kept, v, v_color, objective,    line) {
                line = sprintf("%s(%s)\033[0m", color, rel)
                if (branch_kept != "" || v != "" || objective != "") {
                    line = line sprintf("%*s", max_rel - length(rel), "")
                }
                if (max_branch > 0 && (branch_kept != "" || v != "" || objective != "")) {
                    line = line "  \033[38;5;177m" branch_kept "\033[0m"
                }
                if (max_branch > 0 && (v != "" || objective != "")) {
                    line = line sprintf("%*s", max_branch - length(branch_kept), "")
                }
                if (max_verdict > 0 && (v != "" || objective != "")) {
                    line = line "  " v_color v "\033[0m"
                }
                if (max_verdict > 0 && objective != "") {
                    line = line sprintf("%*s", max_verdict - length(v), "")
                }
                if (objective != "") {
                    line = line "  \033[2m" objective "\033[0m"
                }
                return line
            }

            {
                i = FNR
                lines[i] = $0
                count = i

                # Size the columns from the rows that print, so a long name
                # hidden behind "... and N more" never widens the table.
                if (max_rows > 0 && i > max_rows) {
                    next
                }
                if (length($5) > max_name) {
                    max_name = length($5)
                }
                if (length($6) > max_rel) {
                    max_rel = length($6)
                }
                if (length($4) > max_branch) {
                    max_branch = length($4)
                }
                verdicts[i] = verdict($2, $1)
                if (length(verdicts[i]) > max_verdict) {
                    max_verdict = length(verdicts[i])
                }
            }
            END {
                total = count
                digits = length(total "")
                visible = (max_rows > 0 && total > max_rows) ? max_rows : total
                # Iterate oldest-of-visible down to newest so [1]
                # ends up at the bottom, next to the prompt.
                for (i = visible; i >= 1; i--) {
                    split(lines[i], f, "\t")
                    sha = f[3]; branch_kept = f[4]; name = f[5]; rel = f[6]
                    if (total <= 1) {
                        code = 255
                    } else {
                        code = 255 - int((i - 1) * 16 / (total - 1))
                    }

                    # Fall back to the rank fade for an age too old to
                    # carry a recency tint of its own.
                    color = age_color(rel)
                    if (color == "") {
                        color = sprintf("\033[38;5;%dm", code)
                    }

                    # Brackets hint that the number is a live
                    # `cd` alias bound by `s`/`wta` for this row.
                    idx_str = sprintf("[%*d]", digits, i)
                    lead = sprintf("\033[2m%s\033[0m \033[38;5;80m%-*s\033[0m  ", idx_str, max_name, name)
                    hash = sprintf("\033[33m%s\033[0m ", sha)

                    # Paint "safe to remove" as a cleanup candidate and
                    # anything else as work still held.
                    v = verdicts[i]
                    v_color = "\033[38;5;214m"
                    if (v == "safe to remove") {
                        v_color = "\033[38;5;108m"
                    }
                    objective = t_objective[f[2]]
                    line = row_tail(color, rel, branch_kept, v, v_color, objective)
                    print f[2] "\t" lead "\t" hash "\t" line "\t" row_tail(color, rel, branch_kept, v, v_color, "") "\t" objective
                }
            }
        ' \
        <(printf '%s\n' "${triage}") \
        <(printf '%s\n' "${rows}")
}

git_worktree_list_render() {
    # Render `git_worktree_list_sorted`'s TSV rows, read from stdin, as an
    # indented table under a "<count> worktrees:" header. Show at most the given
    # number of rows; 0 shows every row.
    # Used by rc_status's `s` summary and `wta` so their tables and `wt`'s row
    # numbers agree.
    # Usage:
    #   $ git_worktree_list_sorted | git_worktree_list_render 10

    local max_rows="${1}"

    local rows
    rows="$(cat)"

    local total
    total="$(echo "${rows}" | wc -l | tr -d ' ')"

    local label
    if [[ "${total}" -gt 1 ]]; then
        label="worktrees"
    else
        label="worktree"
    fi

    echo -e "\033[1;36m${total}\033[0m \033[2m${label}:\033[0m"

    if [[ "${max_rows}" -gt 0 && "${total}" -gt "${max_rows}" ]]; then
        echo -e "    \033[2m... and \033[0m\033[1;36m$((total - max_rows))\033[0m\033[2m more\033[0m"
    fi

    echo "${rows}" |
        git_worktree_list_rows "${max_rows}" |
        awk -F'\t' '{ printf "    %s%s%s\n", $2, $3, $4 }'
}

stack_renamed_paths() {
    # Stack each `git status` rename onto three lines: a bare "renamed:" label,
    # then the old and new paths beneath it as a red "-"/green "+" diff. The
    # whole diverging path component(s) (between the shared leading and trailing
    # components) get a muted dark red/green background block, so the move pops
    # out of the unchanged surroundings. Every other line passes through
    # untouched.
    awk '
        # Render one path as a diff line: "<marker> <path>" in <base> color, with
        # the components from index from+1..to on the <seg> background.
        function paint(arr, n, from, to, base, seg, marker,   i, out) {
            out = base marker
            for (i = 1; i <= n; i++) {
                if (i > 1) {
                    out = out "/"
                }
                if (i == from + 1 && to >= from + 1) {
                    out = out "\033[m" seg
                }
                out = out arr[i]
                if (i == to && to >= from + 1) {
                    out = out "\033[m" base
                }
            }
            return out "\033[m"
        }

        {
            raw = $0

            # Match against a color-stripped copy so embedded color codes do not
            # break the pattern.
            bare = raw
            gsub(/\033\[[0-9;]*m/, "", bare)
            if (bare !~ /^[[:space:]]*renamed:[[:space:]]+.+ -> .+$/) {
                print raw
                next
            }

            # Split the line into its leading whitespace (kept as the base
            # indent) and the bare "old -> new" with its trailing reset peeled
            # off.
            match(raw, /^[[:space:]]*/)
            indent = substr(raw, 1, RLENGTH)
            rest = substr(raw, RLENGTH + 1)

            pos = index(rest, "renamed:")
            body = substr(rest, pos + length("renamed:"))
            sub(/^ +/, "", body)

            reset = ""
            if (match(body, /\033\[[0-9;]*m[[:space:]]*$/)) {
                reset = substr(body, RSTART)
                body = substr(body, 1, RSTART - 1)
            }

            # Hang the "- "/"+ " markers left of the path column git printed, so both
            # paths line up under the paths of the neighboring labeled lines.
            match(bare, /^[[:space:]]*renamed:[ ]+/)
            gutter = sprintf("%*s", RLENGTH - length(indent) - 2, "")

            sep = index(body, " -> ")
            old = substr(body, 1, sep - 1)
            new = substr(body, sep + 4)

            # Find the shared leading (p) and trailing (sfx) path components so
            # the whole differing middle component(s) get the background block.
            no = split(old, oa, "/")
            nn = split(new, na, "/")
            p = 0
            while (p < no && p < nn && oa[p + 1] == na[p + 1]) {
                p++
            }
            sfx = 0
            while (sfx < no - p && sfx < nn - p && oa[no - sfx] == na[nn - sfx]) {
                sfx++
            }

            # Color the label magenta so it reads as a header, distinct from the
            # red/green diff below; stay plain when the input was uncolored.
            label_color = (reset != "") ? "\033[35m" : ""
            print indent label_color "renamed:" reset
            if (reset != "") {
                print indent gutter paint(oa, no, p, no - sfx, "\033[31m", "\033[31;48;5;52m", "- ")
                print indent gutter paint(na, nn, p, nn - sfx, "\033[32m", "\033[32;48;5;22m", "+ ")
            } else {
                print indent gutter "- " old
                print indent gutter "+ " new
            }
        }
    '
}

drop_status_framing_lines() {
    # Drop `git status`'s "On branch" line and trailing blank lines, so the
    # status spends no lines on framing. The shell prompt printed right after
    # the status already names the branch.
    # Drop closing lines that repeat a section header too.
    # Example output:
    #   Changes to be committed:
    #           modified:   foo.sh
    awk '
        {
            bare = $0
            gsub(/\033\[[0-9;]*m/, "", bare)
        }

        # Drop only "On branch"; a "HEAD detached at" line says more than the prompt.
        NR == 1 && bare ~ /^On branch / {
            next
        }

        # Drop the in-sync line; only ahead, behind or diverged is news.
        bare ~ /^Your branch is up to date with / {
            next
        }

        # Drop closing lines that restate the "Changes not staged" or "Untracked
        # files" header above; keep "working tree clean", the only line a clean
        # status prints.
        bare ~ /^no changes added to commit/ {
            next
        }
        bare ~ /^nothing added to commit but untracked files present/ {
            next
        }

        # Hold blank lines until a later line shows they are not trailing, and
        # drop the ones left leading by the dropped branch line.
        bare == "" {
            if (printed) {
                blank_count++
            }
            next
        }
        {
            for (; blank_count > 0; blank_count--) {
                print ""
            }
            print
            printed = 1
        }
    '
}

render_clean_rule() {
    # Draw the clean-tree mark as a green rule spanning the terminal, label near the left.
    local width="${COLUMNS:-}"
    if [[ -z "${width}" ]]; then
        width="$(tput cols 2>/dev/null)"
    fi

    if [[ -z "${width}" ]]; then
        width=80
    fi

    local bright_green=$'\033[92m'
    local bold_white=$'\033[1;97m'
    local reset=$'\033[0m'
    local text="Clean."
    local lead_cells=3

    # Count cells by hand, since a byte-counting locale miscounts the emoji: a
    # space each side of the label and between emoji and text, two for the emoji.
    local label_cells=$((1 + 2 + 1 + ${#text} + 1))
    local tail_cells=$((width - lead_cells - label_cells))

    local lead=""
    local tail=""
    local i
    for ((i = 0; i < lead_cells; i++)); do
        lead+="━"
    done
    for ((i = 0; i < tail_cells; i++)); do
        tail+="━"
    done

    printf '%s\n' "${bright_green}${lead} ${bold_white}🟢 ${text}${reset}${bright_green} ${tail}${reset}"
}

drop_clean_tree_line() {
    # Drop `git status`'s "nothing to commit" line and the blank lines it
    # leaves trailing.
    awk '
        {
            bare = $0
            gsub(/\033\[[0-9;]*m/, "", bare)
        }

        bare ~ /^nothing to commit/ {
            next
        }

        # Hold blank lines until a later line shows they are not trailing.
        bare == "" {
            blank_count++
            next
        }
        {
            for (; blank_count > 0; blank_count--) {
                print ""
            }
            print
        }
    '
}

indent_status_paths() {
    # Swap the tab git leads each path with for spaces, which the terminal
    # would otherwise widen to a full 8-column tab stop.
    awk '{ sub(/^\t/, "    "); print }'
}

label_untracked_paths() {
    # Label each `git status` untracked path "untracked:", padded so the path
    # lines up under the labeled paths above it. Read the column from the output
    # rather than assuming git's, since a merge's "both modified:" runs wider.
    awk '
        {
            raw = $0

            # Match against a color-stripped copy so embedded color codes do not
            # break the pattern.
            bare = raw
            gsub(/\033\[[0-9;]*m/, "", bare)

            # Track the section from its unindented header, since an untracked
            # path containing ": " would otherwise read as a labeled line.
            if (bare ~ /^[^[:space:]]/) {
                in_untracked = (bare == "Untracked files:")
                print raw
                next
            }

            # Record the widest label column seen. Rely on git printing the
            # untracked section last, so the column is known before it is used.
            if (!in_untracked && match(bare, /^\t[a-z][a-z ]*:[ ]+/)) {
                if (RLENGTH - 1 > label_width) {
                    label_width = RLENGTH - 1
                }
                print raw
                next
            }

            # Pass through anything else: blank lines, hint lines, other sections.
            if (!in_untracked || bare !~ /^\t[^(]/) {
                print raw
                next
            }

            # Pad to the recorded column, keeping one space when there is no
            # labeled line to line up with or the label outgrows it.
            label = "untracked:"
            width = label_width
            if (width < length(label) + 1) {
                width = length(label) + 1
            }

            # Slip the label in after the tab and any leading color code, so it
            # takes the path color the way git colors its own labels.
            match(raw, /^\t(\033\[[0-9;]*m)*/)
            printf "%s%-*s%s\n", substr(raw, 1, RLENGTH), width, label, substr(raw, RLENGTH + 1)
        }
    '
}

rc_status_warnings() {
    # Print the warnings `s` adds below the status: a missing remote or unpushed
    # commits. Runs in the calling shell so the `dN` aliases it binds stay defined.
    local i

    # Reset the `dN` aliases to their static defaults so a prior unpushed-commits override doesn't linger after pushing. The unpushed block below may then re-override the first N.
    define_default_diff_aliases

    # Warn when no remote is configured.
    if [[ -z "$(git remote)" ]]; then
        echo -e "\033[30;48;5;214m Warning \033[0m\033[38;5;214m:\033[0m no remote configured; commits cannot be pushed"
    else
        # Warn about commits in HEAD that aren't on any remote-tracking ref.
        # Also exclude local master unless HEAD is master, so unpushed master
        # commits don't inflate the count in a worktree or feature branch.
        local exclude_refs=(--remotes)
        local head_branch
        head_branch="$(git symbolic-ref --short HEAD 2>/dev/null)"
        if [[ "${head_branch}" != "master" ]] && git show-ref --verify --quiet refs/heads/master; then
            exclude_refs+=(master)
        fi
        unpushed=$(git rev-list --count HEAD --not "${exclude_refs[@]}" 2>/dev/null)
        if [[ "${unpushed}" -gt 0 ]]; then
            echo -e "\n\033[30;48;5;214m Warning \033[0m\033[38;5;214m:\033[0m There are unpushed commits: \033[1;36m${unpushed}\033[0m"

            # Cap at the highest `dN` diff alias so every listed commit gets one.
            local listing_cap
            listing_cap="$(diff_alias_count)"

            # Prefix each line with its `[dN]` diff alias (d1=HEAD, d2=HEAD~1, ...).
            # Keep `%C(auto)` codes through the awk pipe with `--color=always`.
            # Give the relative date its own column so awk can tint it by recency.
            git log \
                --color=always \
                --max-count="${listing_cap}" \
                --pretty=tformat:"%C(auto)%h%C(reset) %s%x09%cr" \
                HEAD \
                --not "${exclude_refs[@]}" |
                awk -F'\t' "$(relative_age_color_awk)"'
                    {
                        rel = $NF
                        commit = $0
                        sub(/\t[^\t]*$/, "", commit)

                        # Rest at the dim the whole parenthetical used to carry, for an age too old for a recency tint.
                        color = age_color(rel)
                        if (color == "") {
                            color = "\033[2m"
                        }

                        printf "    \033[2m[d%d]\033[0m %s %s(%s)\033[0m\n", NR, commit, color, rel
                    }
                '
            if [[ "${unpushed}" -gt "${listing_cap}" ]]; then
                echo -e "    \033[2m... and \033[0m\033[1;36m$((unpushed - listing_cap))\033[0m\033[2m more\033[0m"
            fi

            # Override `d1`..`d_min` so each shows its listed commit, matching the `[dN]` prefix, rendered the way `dfl` renders the last commit. The static defaults (restored above) stay for the rest.
            local hash
            i=1
            while IFS= read -r hash; do
                alias "d${i}=git_diff_last ${hash}"
                i=$((i + 1))
            done < <(git log -n "${listing_cap}" --format="%h" HEAD --not "${exclude_refs[@]}")
        fi
    fi
}

rc_status_lists() {
    # Print the main checkout's Claude sessions and linked worktrees. Runs in the
    # calling shell so the digit and `rN` aliases it binds stay defined.

    # Notice uncleaned linked worktrees, only from the main checkout.
    local main_toplevel
    local current_toplevel
    main_toplevel="$(git worktree list | awk 'NR==1 {print $1}')"
    current_toplevel="$(git rev-parse --show-toplevel)"
    if [[ "${main_toplevel}" == "${current_toplevel}" ]]; then
        local worktree_count
        local worktree_rows=""
        local hidden_worktrees=0
        local max_worktree_rows=10
        worktree_count="$(git worktree list | awk 'NR>1' | wc -l | tr -d ' ')"
        if [[ "${worktree_count}" -gt 0 ]]; then
            local sorted_worktrees
            sorted_worktrees="$(git_worktree_list_sorted)"

            # Bind digit aliases `1`..`N` (capped at the visible rows)
            # to `cd <worktree-path>` so the user can jump to the Nth
            # worktree by typing its index after running `s`.
            local idx=1
            local entry
            while read -r entry; do
                if [[ "${idx}" -gt "${max_worktree_rows}" ]]; then
                    break
                fi
                alias -- "${idx}"="cd ${entry}"
                idx=$((idx + 1))
            done < <(echo "${sorted_worktrees}" | awk -F'\t' '{print $2}')

            # Cap the table at the rows the digit aliases cover.
            worktree_rows="$(echo "${sorted_worktrees}" | git_worktree_list_rows "${max_worktree_rows}")"
            if [[ "${worktree_count}" -gt "${max_worktree_rows}" ]]; then
                hidden_worktrees=$((worktree_count - max_worktree_rows))
            fi
        fi

        # List the Claude sessions filed here and under each visible
        # worktree, main checkout only, each worktree under its newest.
        # Retune with CLAUDE_SESSION_LIST_MAX_AGE_DAYS (0 keeps every age),
        # CLAUDE_SESSION_LIST_MIN_ROWS and CLAUDE_SESSION_LIST_MAX_ROWS (0 caps none).
        local claude_sessions
        local resume_file
        resume_file="$(mktemp "${TMPDIR:-/tmp}/claude_session_resume.XXXXXX")"
        claude_sessions="$(claude_session_list_render "${current_toplevel}" "${CLAUDE_SESSION_LIST_MAX_AGE_DAYS:-7}" "${CLAUDE_SESSION_LIST_MIN_ROWS:-3}" "${CLAUDE_SESSION_LIST_MAX_ROWS:-5}" "${worktree_rows}" "${hidden_worktrees}" "${resume_file}")"
        if [[ -n "${claude_sessions}" ]]; then
            echo
            echo "${claude_sessions}"
        fi

        # Bind `r1`..`rN` to resume each listed session from the folder
        # claude filed it under, as the digit aliases jump to worktrees.
        local resume_label
        local resume_dir
        local resume_id
        while IFS=$'\t' read -r resume_label resume_dir resume_id; do
            alias -- "${resume_label}"="cd $(printf '%q' "${resume_dir}") && claude_run ${resume_id}"
        done <"${resume_file}"
        rm -- "${resume_file}"
    fi
}

rc_status() {
    clear

    if is_git; then
        local status_text

        # Show untracked files individually rather than under a collapsed parent dir.
        # Pass before "$@" so a caller's `--untracked-files=...` still wins.
        # Force color so the rename stacker's pipe keeps git's status colors.
        status_text="$(
            git \
                -c color.status="always" \
                status \
                --untracked-files="all" \
                "$@" |
                label_untracked_paths |
                stack_renamed_paths |
                indent_status_paths |
                drop_status_framing_lines
        )"

        # Hold back the clean-tree line: it prints only when nothing else about
        # this checkout does, since beside that it says nothing the reader needs.
        local trimmed_status
        trimmed_status="$(printf '%s\n' "${status_text}" | drop_clean_tree_line)"
        if [[ -n "${trimmed_status}" ]]; then
            printf '%s\n' "${trimmed_status}"
        fi

        # Run extra checks only when called with no args, to avoid noise on `s -s` etc.
        # Buffer them in a file, not a `$(...)` subshell, so the aliases they bind survive.
        local warnings_output=""
        local lists_output=""
        if [[ "${#}" -eq 0 ]]; then
            local extras_file
            extras_file="$(mktemp "${TMPDIR:-/tmp}/rc_status_extras.XXXXXX")"
            rc_status_warnings >"${extras_file}"
            warnings_output="$(<"${extras_file}")"
            rc_status_lists >"${extras_file}"
            lists_output="$(<"${extras_file}")"
            rm -- "${extras_file}"
        fi

        # Judge clean from this checkout's status and warnings alone; the
        # session and worktree lists report elsewhere, so the mark closes the
        # output beneath them.
        local clean_output=""
        if [[ -n "${warnings_output}" ]]; then
            if [[ -n "${trimmed_status}" ]]; then
                printf '%s\n' "${warnings_output}"
            else
                # Drop the blank lines that would separate it from a status
                # that printed nothing.
                printf '%s\n' "${warnings_output}" | awk 'NF || printed { printed = 1; print }'
            fi
        elif [[ -z "${trimmed_status}" && -n "${status_text}" ]]; then
            local bare_status
            bare_status="$(printf '%s\n' "${status_text}" | sed $'s/\033\\[[0-9;]*m//g')"

            # Swap git's clean-tree sentence for a glanceable mark; pass any
            # other "nothing to commit" wording through as git wrote it.
            if [[ "${bare_status}" == "nothing to commit, working tree clean" ]]; then
                clean_output="$(render_clean_rule)"
            else
                clean_output="${status_text}"
            fi
        fi

        if [[ -n "${lists_output}" ]]; then
            if [[ -n "${trimmed_status}" || -n "${warnings_output}" ]]; then
                printf '%s\n' "${lists_output}"
            else
                # Drop the blank lines that would separate it from a status
                # that printed nothing.
                printf '%s\n' "${lists_output}" | awk 'NF || printed { printed = 1; print }'
            fi
        fi

        if [[ -n "${clean_output}" ]]; then
            # Set the mark apart from the lists above it.
            if [[ -n "${lists_output}" ]]; then
                echo
            fi
            printf '%s\n' "${clean_output}"
        fi
    elif is_g; then
        pending
    else
        l
    fi
}

grep_checkout() {
    find="${@}"

    # List names alone; `branches' appends a relative date that splits into
    # junk entries below.
    local_branches="refs/heads/"
    branch_list="$(
        git for-each-ref \
            --format="%(refname:short)" \
            --sort="committerdate" \
            "${local_branches}" |
            \grep "${find}"
    )"

    if [[ -z "${branch_list}" ]]; then
        return 1
    fi

    # Read one name per line; a bare `for' splits each name on whitespace.
    while IFS= read -r branch; do
        replace="\033[38;5;160m${find}\033[39m"
        line=${branch//$find/$replace}
        echo -e "${line}"
    done <<<"${branch_list}"

    while IFS= read -r branch; do
        colorful_branch=$(echo -e "\033[38;5;141m${branch}\033[39m")
        response="$(display_confirm_prompt_info "Checkout ${colorful_branch}?")"
        echo # Move to a new line.
        if [[ $response =~ ^[Yy]$ ]]; then
            echo "checking out ${branch}"
            checkout "${branch}"
            break
        fi
    done <<<"${branch_list}"
}

grep_merge() {
    find="${@}"

    # List names alone; `branches' appends a relative date that splits into
    # junk entries below.
    local_branches="refs/heads/"
    branch_list="$(
        git for-each-ref \
            --format="%(refname:short)" \
            --sort="committerdate" \
            "${local_branches}" |
            \grep "${find}"
    )"

    if [[ -z "${branch_list}" ]]; then
        return 1
    fi

    # Read one name per line; a bare `for' splits each name on whitespace.
    while IFS= read -r branch; do
        replace="\033[38;5;160m${find}\033[39m"
        line=${branch//$find/$replace}
        echo -e "${line}"
    done <<<"${branch_list}"

    while IFS= read -r branch; do
        colorful_branch=$(echo -e "\033[38;5;141m${branch}\033[39m")
        response="$(display_confirm_prompt_caution "Merge ${colorful_branch}?")"
        echo # Move to a new line.
        if [[ $response =~ ^[Yy]$ ]]; then
            echo "merging ${branch}"
            merge "${branch}"
            break
        fi
    done <<<"${branch_list}"
}

diff_highlight() {
    if $DIFF_HIGHLIGHT_INSTALLED; then
        if [[ "${OSTYPE}" == "darwin"* ]]; then
            local homebrew_prefix="${HOMEBREW_PREFIX}"
            if [[ -z "${HOMEBREW_PREFIX}" ]]; then
                homebrew_prefix="/usr/local"
            fi

            "${homebrew_prefix}/Cellar/git/"*"/share/git-core/contrib/diff-highlight/diff-highlight" | less -m
        elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
            diff-highlight
        fi
    fi
}

diff_strings_like_files() {
    string_1="${1}"
    string_2="${2}"
    if $DIFF_HIGHLIGHT_INSTALLED && $COLORDIFF_INSTALLED; then
        diff --unified <(echo "${string_1}") <(echo "${string_2}") | diff_highlight | colordiff | tail -n +4
    elif $DIFF_SO_FANCY_INSTALLED; then
        diff --unified <(echo "${string_1}") <(echo "${string_2}") | diff-so-fancy | tail -n +5
    elif $COLORDIFF_INSTALLED; then
        diff --unified <(echo "${string_1}") <(echo "${string_2}") | colordiff | tail -n +4
    else
        diff --unified <(echo "${string_1}") <(echo "${string_2}") | tail -n +4
    fi
}
alias diff_like_files="diff_strings_like_files"

export P4DIFF="~/.dot-star/tools/version_control/p4diff.sh"

main_and_pull() {
    rc_checkout_default_branch &&
        git pull
}

alias mp="main_and_pull"

commit_work_in_progress() {
    # $ wip
    # >> git commit -m "wip"
    # $ wip the thing
    # >> git commit -m "wip the thing"
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="wip"
    else
        message="wip ${thing}"
    fi

    rc_commit "${message}"
}
alias wi="commit_work_in_progress"
alias wip="commit_work_in_progress"

commit_work_in_progress_no_verify() {
    # $ nwip
    # >> git commit -m "wip" --no-verify
    # $ nwip the thing
    # >> git commit -m "wip the thing" --no-verify
    thing="${@}"

    if [[ -z "${thing}" ]]; then
        message="wip"
    else
        message="wip ${thing}"
    fi

    rc_commit_no_verify "${message}"
}
alias nvwip="commit_work_in_progress_no_verify"
alias nwip="commit_work_in_progress_no_verify"

git_swap_last_two_commits() {
    # Ensure working directory is clean.
    if ! git diff-index --quiet HEAD --; then
        echo "Error: There are unstaged changes. Commit or stash them first."
        return 1
    fi

    local current_branch="$(git rev-parse --abbrev-ref @{-2})"
    echo "current_branch: ${current_branch}"

    # Grab hashes of the last two commits.
    local commit_a="$(git rev-parse HEAD)"
    local commit_b="$(git rev-parse HEAD~1)"
    local commit_parent="$(git rev-parse HEAD~2)"

    echo "commit_a: ${commit_a}"
    echo "commit_b: ${commit_b}"
    echo "commit_parent: ${commit_parent}"

    # Move to the parent commit (detached HEAD).
    git checkout "${commit_parent}" ||
        return 1

    # Apply the first commit.
    if ! git cherry-pick "${commit_a}"; then
        git cherry-pick --abort &&
            git checkout -

        echo "Error: Conflict detected while applying ${commit_a}. Aborting."
        return 1
    fi

    # Apply the second commit.
    if ! git cherry-pick "${commit_b}"; then
        git cherry-pick --abort &&
            git checkout -

        echo "Error: Conflict detected while applying ${commit_b}. Aborting."
        return 1
    fi

    git branch -f "${current_branch}" HEAD &&
        git checkout "${current_branch}" &&
        echo "✅ Successfully swapped the last 2 commits: ${commit_b} and ${commit_a})"
}
alias swap="git_swap_last_two_commits"

open_pull_request() {
    gh pr view --web
}

alias pr="open_pull_request"

git_pr_authors() {
    # List the top authors of files in the current PR, excluding yourself, to
    # surface who knows the code (likely reviewers).
    if ! is_git; then
        echo "Not a git repository."
        return 1
    fi

    local me="$(git config user.name)"
    local files
    files="$(gh pr view --json files --jq '.files[].path')"
    if [[ -z "${files}" ]]; then
        echo "No pull request found for the current branch."
        return 1
    fi

    git log --format='%an' -- ${files} |
        \grep --invert-match --fixed-strings "${me}" |
        sort |
        uniq -c |
        sort --reverse --numeric-sort |
        head --lines=10
}
alias prr="git_pr_authors"
alias reviewers="git_pr_authors"
alias whoknows="git_pr_authors"

conditional_gh() {
    # Open the current repository or list repositories; passthrough to gh
    # otherwise.
    # (in a git repo, no args)
    # $ gh
    # >> gh browse
    # (not in a git repo, no args)
    # $ gh
    # >> github_repositories
    # (with args, passthrough)
    # $ gh pr list
    # >> gh pr list
    if [[ "${#}" -eq 0 ]]; then
        if is_git; then
            open_repository
        else
            github_repositories
        fi
    else
        command gh "${@}"
    fi
}
alias gh="conditional_gh"
alias ghr="github_repositories"
alias gr="github_repositories"

open_repository() {
    # Open the current repository on GitHub or a specific file on GitHub.
    # $ repo
    # >> gh browse
    # $ repo src/main.py
    # >> gh browse src/main.py
    # $ repo src/main.py:100
    # >> gh browse src/main.py:100
    command gh browse "${@}"
}
alias repo="open_repository"
