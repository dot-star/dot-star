#!/usr/bin/env bash
# Exercise `rc_push` against a throwaway repo and bare remotes: every accepted
# argument shape must push the HEAD `s` stamped even when a commit lands between
# the guard and the push, and every other shape must be refused.
# Usage:
#   $ bash tools/version_control/.aliases_push_saved_head_test.sh [<checkout to test>]

set -euo pipefail

# Ignore global and system git config, so personal settings and global commit hooks can't sway or slow the test.
export GIT_CONFIG_GLOBAL="/dev/null"
export GIT_CONFIG_NOSYSTEM=1

# Set an identity for every commit, rebase and merge, since a CI runner has no account name for git to guess one from.
export GIT_AUTHOR_NAME="test"
export GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="test"
export GIT_COMMITTER_EMAIL="test@example.com"

# Default to the checkout this script lives in.
checkout="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

root="$(command mktemp -d)"
trap 'rm -rf "${root}"' EXIT

cd "${root}"
git init \
    --quiet \
    --bare \
    --initial-branch=master \
    origin.git
git init \
    --quiet \
    --bare \
    --initial-branch=master \
    other.git
git init \
    --quiet \
    --bare \
    --initial-branch=master \
    public.git
git init \
    --quiet \
    --initial-branch=master \
    repo
cd repo
git remote add origin ../origin.git
git remote add other ../other.git
git remote add public ../public.git
git config push.default current

commit() {
    git \
        -c user.name="test" \
        -c user.email="test@example.com" \
        commit \
        --quiet \
        --allow-empty \
        --message="${1}"
}

commit "base"
git push \
    --quiet \
    --set-upstream \
    origin \
    master

source "${checkout}/tools/version_control/.aliases.sh" >/dev/null 2>&1 || true
set +e

# Load only the real default-branch lookup, rather than sourcing all of
# tools/bash/.aliases.sh, which ends a non-interactive shell.
eval "$(sed -n '/^git_default_branch() {$/,/^}$/p' "${checkout}/tools/bash/.aliases.sh")"

# Simulate a promote or merge landing after the guard passes: commit once the
# real guard returns, so a push that looks HEAD up again ships "sneaked in".
eval "$(declare -f rc_push_guard | sed '1s/rc_push_guard/real_rc_push_guard/')"
rc_push_guard() {
    real_rc_push_guard || return 1
    commit "sneaked in"
}

failures=0

pass() {
    echo "✓ ${1}"
}

fail() {
    echo "✗ ${1}"
    failures=$((failures + 1))
}

# Strip ANSI color codes, so checks match the wording rather than the paint.
uncolored() {
    printf '%s' "${1}" |
        sed $'s/\e\\[[0-9;]*m//g'
}

# Assert `rc_push <args>` pushed the stamped commit to <remote>'s <branch>.
expect_pushed() {
    local label="${1}"
    local remote_git="${2}"
    local branch="${3}"
    shift 3

    commit "reviewed ${label}"
    rc_push_guard_stamp
    local stamped
    stamped="$(git rev-parse HEAD)"

    local output
    output="$(rc_push "$@" 2>&1)"
    local status="${?}"

    local pushed
    pushed="$(git --git-dir="../${remote_git}" rev-parse --verify --quiet "refs/heads/${branch}")"

    if [[ "${status}" -ne 0 ]]; then
        fail "${label}: rc_push exited ${status}: ${output}"
    elif [[ "${pushed}" != "${stamped}" ]]; then
        fail "${label}: ${remote_git} ${branch} holds ${pushed}, not stamped ${stamped}"
    else
        pass "${label}: ${remote_git} ${branch} holds the stamped commit"
    fi
}

# Print every ref of every bare remote beside the repo, whichever layout is live.
remote_refs() {
    local remote_git
    for remote_git in ../*.git; do
        git --git-dir="${remote_git}" for-each-ref
    done
}

# Assert `rc_push <args>` refused and left every remote untouched.
expect_refused() {
    local label="${1}"
    shift 1

    commit "reviewed ${label}"
    rc_push_guard_stamp

    local before
    before="$(remote_refs)"

    local output
    output="$(rc_push "$@" 2>&1)"
    local status="${?}"

    local after
    after="$(remote_refs)"

    if [[ "${status}" -eq 0 ]]; then
        fail "${label}: rc_push succeeded"
    elif [[ "${before}" != "${after}" ]]; then
        fail "${label}: a remote changed"
    else
        pass "${label}: refused ($(echo "${output}" | head -1))"
    fi
}

main_checkout_cases() {
    echo "Main checkout:"
    expect_pushed "no args" origin.git master
    expect_pushed "<remote>" other.git master other
    expect_pushed "<remote> <current branch>" origin.git master origin master
    expect_refused "<remote> <other branch>" origin feature
    expect_pushed "--force" origin.git master --force
    expect_pushed "<remote> --force" other.git master other --force
    expect_refused "flag" --no-verify
    expect_refused "refspec" origin master:feature
    expect_refused "three args" origin master extra
    expect_refused "unknown remote" nowhere

    git branch --unset-upstream
    expect_refused "no push remote"

    # Require a remote named public to be typed out, even when the branch tracks it.
    git config branch.master.remote public
    expect_refused "no args, tracking public"
    expect_pushed "public named" public.git master public
    git config --unset branch.master.remote

    # Publish the refused cases' leftovers, so the detached HEAD below is refused
    # for being detached rather than for unpushed master commits under it.
    git push --quiet origin master
    git checkout --quiet --detach
    expect_refused "detached HEAD" origin
    git checkout --quiet master

    # Publish the main-checkout cases' leftovers, so the worktree branches below
    # start with no unpushed master commits under them.
    git push --quiet origin master
    echo

    echo "Post-git-push hook:"

    # Log each run of the repo's hook, excluded from git so the guard sees a clean tree.
    hook_runs="${root}/post_git_push_runs"
    mkdir hooks
    printf '#!/bin/sh\necho "ran" >>"%s"\n' "${hook_runs}" >hooks/post_git_push.sh
    \chmod +x hooks/post_git_push.sh
    echo "hooks/" >>.git/info/exclude

    expect_pushed "hook present" origin.git master origin
    if [[ "$(cat "${hook_runs}")" == "ran" ]]; then
        pass "hook present: hook ran once after the push"
    else
        fail "hook present: hook runs logged '$(cat "${hook_runs}")', not one"
    fi

    expect_refused "hook present, push refused" origin feature
    if [[ "$(cat "${hook_runs}")" == "ran" ]]; then
        pass "hook present, push refused: hook didn't run"
    else
        fail "hook present, push refused: hook runs logged '$(cat "${hook_runs}")'"
    fi

    rm -r hooks

    # Publish the hook cases' leftovers, so the worktree branches below start
    # with no unpushed master commits under them.
    git push --quiet origin master
    echo

    echo "Worktree branch, default-branch mode:"
    git checkout --quiet -b worktree-fix-login master
    DOTSTAR_WORKTREE_PUSH="default-branch" expect_pushed "push to default branch" origin.git master
    echo

    echo "Worktree branch, pr-branch mode:"
    git checkout --quiet -b worktree-asmith+add-login master
    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_pushed "first push" origin.git asmith/add-login

    upstream="$(git rev-parse --abbrev-ref '@{upstream}' 2>/dev/null)"
    if [[ "${upstream}" == "origin/asmith/add-login" ]]; then
        pass "first push: upstream set to ${upstream}"
    else
        fail "first push: upstream is '${upstream}', not origin/asmith/add-login"
    fi

    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_pushed "repeat push via upstream" origin.git asmith/add-login

    # Move the remote branch to a commit this checkout never fetched, the way
    # another writer's push would, leaving origin/asmith/add-login stale.
    stranger="$(
        git \
            -c user.name="other" \
            -c user.email="other@example.com" \
            commit-tree \
            -m "other writer" \
            "HEAD^{tree}"
    )"
    git push --quiet origin "${stranger}:refs/heads/stranger"
    git --git-dir=../origin.git update-ref refs/heads/asmith/add-login "${stranger}"
    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_refused "--force over unfetched remote work" --force
    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_refused "-f over unfetched remote work" -f

    # Refuse even once fetched: fetching shows the commit, it doesn't put it in the branch.
    git fetch --quiet origin
    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_refused "--force over fetched remote work" --force
    echo

    echo "Worktree branch carrying unpushed master commits:"
    git checkout --quiet master

    # Catch local master up with the default-branch push above, which moved only the remote's.
    git fetch --quiet origin
    git merge \
        --quiet \
        --ff-only \
        origin/master
    git branch --quiet --set-upstream-to=origin/master master
    commit "master only"

    # Run from a real linked worktree, where `master` is checked out elsewhere.
    git worktree add \
        --quiet \
        -b worktree-asmith+riders \
        ../riders-worktree
    cd ../riders-worktree
    commit "branch work"

    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_refused "push with master commits under HEAD"

    # Run the rebase the refusal prints, the way a protected master leaves no other way out.
    rc_push_guard_stamp
    remedy="$(rc_push_guard | grep --only-matching 'git rebase --onto .*')"
    if [[ "${remedy}" == "git rebase --onto origin/master master" ]]; then
        pass "refusal: names the rebase off master's upstream"
    else
        fail "refusal: remedy is '${remedy}'"
    fi
    ${remedy} --quiet

    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_pushed "push after the rebase" origin.git asmith/riders

    # Check the branch landed first, since a missing branch has no log for the grep below to match.
    if ! git \
        --git-dir="../origin.git" \
        rev-parse \
        --verify \
        --quiet \
        "refs/heads/asmith/riders" >/dev/null; then
        fail "push after the rebase: asmith/riders never reached origin"
    elif git --git-dir=../origin.git log --format='%s' refs/heads/asmith/riders | grep --quiet --line-regexp 'master only'; then
        fail "push after the rebase: master commit reached the pull request branch"
    else
        pass "push after the rebase: master commit left out"
    fi
    echo

}

main_branch_cases() {
    echo "Worktree branch carrying unpushed main commits:"

    # Rebuild the layout under its own directory, so `../origin.git` names this repo's remote.
    mkdir "${root}/main"
    cd "${root}/main"
    git init \
        --quiet \
        --bare \
        --initial-branch=main \
        origin.git
    git init \
        --quiet \
        --bare \
        --initial-branch=main \
        other.git
    git init \
        --quiet \
        --initial-branch=main \
        repo
    cd repo
    git remote add origin ../origin.git
    commit "base"
    git push \
        --quiet \
        --set-upstream \
        origin \
        main
    commit "main only"

    git worktree add \
        --quiet \
        -b worktree-asmith+main-riders \
        ../riders-worktree
    cd ../riders-worktree
    commit "branch work"

    DOTSTAR_WORKTREE_PUSH="pr-branch" expect_refused "push with main commits under HEAD"

    rc_push_guard_stamp
    remedy="$(rc_push_guard | grep --only-matching 'git rebase --onto .*')"
    if [[ "${remedy}" == "git rebase --onto origin/main main" ]]; then
        pass "refusal: names the rebase off main's upstream"
    else
        fail "refusal: remedy is '${remedy}'"
    fi
    echo

}

remote_ahead_cases() {
    echo "Main checkout, remote ahead:"

    # Rebuild the layout under its own directory, with a second clone standing in for another contributor.
    mkdir "${root}/ahead"
    cd "${root}/ahead"
    git init \
        --quiet \
        --bare \
        --initial-branch=master \
        public.git
    git clone --quiet public.git contributor 2>/dev/null
    git init \
        --quiet \
        --initial-branch=master \
        repo
    cd repo
    git remote add public ../public.git

    # Give the rebase a committer identity, since it rewrites commits.
    git config user.name "test"
    git config user.email "test@example.com"
    commit "base"
    git push --quiet public master

    # Land a commit on the remote that HEAD lacks.
    push_contributor_commit() {
        local label="${1}"

        git -C ../contributor pull --quiet origin master
        git \
            -C ../contributor \
            -c user.name="bot" \
            -c user.email="bot@example.com" \
            commit \
            --quiet \
            --allow-empty \
            --message="${label}"
        git -C ../contributor push --quiet origin master
    }

    push_contributor_commit "bot work"
    push_contributor_commit "more bot work"
    remote_tip="$(git --git-dir=../public.git rev-parse refs/heads/master)"
    incoming="$(
        git --git-dir=../public.git log \
            --format='    %h %s' \
            --max-count=2 \
            refs/heads/master
    )"
    commit "reviewed rebase"
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    status="${?}"
    output="$(uncolored "${output}")"
    expected_listing="Remote \"public\" has 2 incoming commits:
${incoming}
Rebasing onto public/master..."
    if [[ "${status}" -eq 0 ]]; then
        fail "rejected push: rc_push succeeded"
    elif [[ "${output}" != *"${expected_listing}"* ]]; then
        fail "rejected push: incoming commits not listed before the rebase: ${output}"
    elif [[ "$(git --git-dir=../public.git rev-parse refs/heads/master)" != "${remote_tip}" ]]; then
        fail "rejected push: pushed again after the rebase"
    elif ! git merge-base --is-ancestor "${remote_tip}" HEAD; then
        fail "rejected push: HEAD not rebased onto public/master: ${output}"
    elif [[ "${output}" != *"Next steps: run \`s\` and then \`pus\` again"* ]]; then
        fail "rejected push: no hint to review and push again: ${output}"
    else
        pass "rejected push: rebased onto public/master without pushing again"
    fi

    # Land a commit on the remote that sets <file> to <content>.
    push_contributor_file_commit() {
        local label="${1}"
        local file="${2}"
        local content="${3}"

        git -C ../contributor pull --quiet origin master
        echo "${content}" >"../contributor/${file}"
        git -C ../contributor add "${file}"
        push_contributor_commit "${label}"
    }

    # Run the real guard for the stash cases, since the sneaked-in commit would
    # commit the very edits they set aside.
    rc_push_guard() {
        real_rc_push_guard
    }

    # Stash a staged edit around the rebase, leaving another checkout's stash alone.
    echo "tracked" >tracked.txt
    echo "other" >other.txt
    git add tracked.txt other.txt
    commit "add tracked"
    git push --quiet public master
    echo "another checkout's edit" >other.txt
    git stash push \
        --quiet \
        --message="another checkout's"
    unrelated="$(git rev-parse refs/stash)"
    push_contributor_commit "bot work beside a staged edit"
    remote_tip="$(git --git-dir=../public.git rev-parse refs/heads/master)"
    commit "reviewed staged"
    echo "staged" >tracked.txt
    git add tracked.txt
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    output="$(uncolored "${output}")"
    if [[ "${output}" != *"Remote \"public\" has 1 incoming commit:"* ]]; then
        fail "staged edit: single incoming commit not counted in the singular: ${output}"
    elif ! git merge-base --is-ancestor "${remote_tip}" HEAD; then
        fail "staged edit: HEAD not rebased onto public/master: ${output}"
    elif [[ "$(git diff --cached --name-only)" != "tracked.txt" ]]; then
        fail "staged edit: tracked.txt not staged after the rebase: ${output}"
    elif [[ "$(<tracked.txt)" != "staged" ]]; then
        fail "staged edit: tracked.txt lost the edit"
    elif [[ "$(git stash list --format='%H')" != "${unrelated}" ]]; then
        fail "staged edit: stash stack isn't just the other checkout's entry: $(git stash list)"
    elif [[ "${output}" != *"Next steps: run \`s\` and then \`pus\` again"* ]]; then
        fail "staged edit: no hint to review and push again: ${output}"
    else
        pass "staged edit: rebased and restored staged, other stash untouched"
    fi
    git reset \
        --quiet \
        --hard
    git push --quiet public master

    # Conflict the restored edit with an incoming commit to the same file.
    echo "mine" >tracked.txt
    push_contributor_file_commit "bot edits tracked" tracked.txt "theirs"
    remote_tip="$(git --git-dir=../public.git rev-parse refs/heads/master)"
    commit "reviewed stash conflict"
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    output="$(uncolored "${output}")"
    if ! git merge-base --is-ancestor "${remote_tip}" HEAD; then
        fail "stash conflict: HEAD not rebased onto public/master: ${output}"
    elif [[ "$(git diff --name-only --diff-filter=U)" != "tracked.txt" ]]; then
        fail "stash conflict: tracked.txt not left conflicted: $(git status --porcelain)"
    elif [[ "$(git stash list --format='%H' | wc -l | tr -d ' ')" != "2" ]]; then
        fail "stash conflict: stash entry dropped despite the conflict: $(git stash list)"
    elif [[ "${output}" != *"claude "*"I just popped a stash that conflicted"*"tracked.txt"* ]]; then
        fail "stash conflict: no Claude handoff naming the file: ${output}"
    else
        pass "stash conflict: stash kept, handoff to Claude printed"
    fi
    git reset \
        --quiet \
        --hard
    git stash drop --quiet
    git push --quiet public master

    # Stop the rebase itself on a conflict, with a dirty edit stashed beside it.
    echo "local" >tracked.txt
    git add tracked.txt
    commit "local edits tracked"
    push_contributor_file_commit "bot edits tracked again" tracked.txt "remote"
    remote_tip="$(git --git-dir=../public.git rev-parse refs/heads/master)"
    echo "dirty" >other.txt
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    status="${?}"
    output="$(uncolored "${output}")"
    if [[ "${status}" -eq 0 ]]; then
        fail "rebase conflict: rc_push succeeded"
    elif [[ "$(git --git-dir=../public.git rev-parse refs/heads/master)" != "${remote_tip}" ]]; then
        fail "rebase conflict: pushed anyway"
    elif ! rc_push_is_rebasing; then
        fail "rebase conflict: no rebase left waiting: ${output}"
    elif [[ "$(git stash list --format='%H' | wc -l | tr -d ' ')" != "2" ]]; then
        fail "rebase conflict: stash restored mid-rebase: $(git stash list)"
    elif [[ "${output}" != *"stopped on a conflict"*"claude "*"git stash apply --index"* ]]; then
        fail "rebase conflict: no Claude handoff naming the stash: ${output}"
    else
        pass "rebase conflict: stash kept until the rebase is done, handoff printed"
    fi
    git rebase --abort
    git stash drop --quiet
    git reset \
        --quiet \
        --hard \
        public/master

    # Block the rebase from starting with an untracked file an incoming commit adds,
    # which the stash leaves behind.
    echo "untracked" >blocker.txt
    push_contributor_file_commit "bot adds blocker" blocker.txt "incoming"
    commit "reviewed blocked"
    echo "dirty" >tracked.txt
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    status="${?}"
    output="$(uncolored "${output}")"
    if [[ "${status}" -eq 0 ]]; then
        fail "blocked rebase: rc_push succeeded"
    elif rc_push_is_rebasing; then
        fail "blocked rebase: a rebase was left waiting: ${output}"
    elif [[ "${output}" != *"didn't finish"* ]]; then
        fail "blocked rebase: no error naming it: ${output}"
    elif [[ "$(<tracked.txt)" != "dirty" ]]; then
        fail "blocked rebase: tracked.txt lost the edit: ${output}"
    elif [[ "$(git stash list --format='%H')" != "${unrelated}" ]]; then
        fail "blocked rebase: stash entry left behind: $(git stash list)"
    else
        pass "blocked rebase: edits put straight back"
    fi
    rm blocker.txt
    git fetch --quiet public
    git reset \
        --quiet \
        --hard \
        public/master

    # Restore the sneaked-in commit for the cases below.
    rc_push_guard() {
        real_rc_push_guard || return 1
        commit "sneaked in"
    }

    # Reject for a reason other than the remote being ahead.
    git pull --quiet --rebase public master
    printf '#!/bin/sh\nexit 1\n' >../public.git/hooks/pre-receive
    \chmod +x ../public.git/hooks/pre-receive
    commit "reviewed hook"
    rc_push_guard_stamp

    output="$(rc_push public 2>&1)"
    status="${?}"
    if [[ "${status}" -eq 0 ]]; then
        fail "hook rejection: rc_push succeeded"
    elif [[ "${output}" == *"incoming"* ]]; then
        fail "hook rejection: tried to rebase: ${output}"
    elif [[ "${output}" != *"git push options:"* ]]; then
        fail "hook rejection: plain failure hint missing: ${output}"
    else
        pass "hook rejection: plain failure hint, no rebase"
    fi
    echo

    echo "Worktree branch, default-branch mode, remote ahead:"

    # Publish master's leftovers under the `origin` name default-branch mode pushes to,
    # so the worktree branch starts with no unpushed master commits under it.
    rm ../public.git/hooks/pre-receive
    git remote add origin ../public.git
    git push --quiet origin master
    git fetch --quiet origin

    git worktree add \
        --quiet \
        -b worktree-fix-ahead \
        ../ahead-worktree
    cd ../ahead-worktree
    push_contributor_commit "bot work on default branch"
    remote_tip="$(git --git-dir=../public.git rev-parse refs/heads/master)"
    commit "reviewed worktree rebase"
    rc_push_guard_stamp

    output="$(DOTSTAR_WORKTREE_PUSH="default-branch" rc_push 2>&1)"
    status="${?}"
    output="$(uncolored "${output}")"
    if [[ "${status}" -eq 0 ]]; then
        fail "rejected push: rc_push succeeded"
    elif [[ "$(git --git-dir=../public.git rev-parse refs/heads/master)" != "${remote_tip}" ]]; then
        fail "rejected push: pushed again after the rebase"
    elif ! git merge-base --is-ancestor "${remote_tip}" HEAD; then
        fail "rejected push: HEAD not rebased onto origin/master: ${output}"
    elif [[ "${output}" != *"Remote \"origin\" has 1 incoming commit:"* ]]; then
        fail "rejected push: incoming commit not listed: ${output}"
    elif [[ "${output}" == *"git push options:"* ]]; then
        fail "rejected push: plain failure hint printed beside the rebase: ${output}"
    else
        pass "rejected push: rebased onto origin/master without pushing again"
    fi
    echo

}

rewritten_branch_cases() {
    echo "Pull request branch, rebased after its first push:"

    # Rebuild the layout under its own directory, so `../origin.git` names this repo's remote.
    mkdir "${root}/rewritten"
    cd "${root}/rewritten"
    git init \
        --quiet \
        --bare \
        --initial-branch=main \
        origin.git
    git init \
        --quiet \
        --bare \
        --initial-branch=main \
        other.git
    git init \
        --quiet \
        --initial-branch=main \
        repo
    cd repo
    git remote add origin ../origin.git

    # Give the rebase a committer identity, since it rewrites commits.
    git config user.name "test"
    git config user.email "test@example.com"
    commit "base"
    git push --quiet origin main

    # Push a branch, move main under it, then rebase the branch the way `rbm` does.
    git checkout --quiet -b asmith/add-login
    echo "login" >login.txt
    git add login.txt
    commit "add login"
    git push \
        --quiet \
        --set-upstream \
        origin \
        asmith/add-login
    git checkout --quiet main
    commit "main moved"
    git push --quiet origin main
    git checkout --quiet asmith/add-login
    git rebase --quiet main
    remote_tip="$(git --git-dir=../origin.git rev-parse refs/heads/asmith/add-login)"
    rebased="$(git rev-parse HEAD)"
    rc_push_guard_stamp

    output="$(rc_push 2>&1)"
    status="${?}"
    output="$(uncolored "${output}")"
    if [[ "${status}" -eq 0 ]]; then
        fail "rewritten branch: rc_push succeeded"
    elif [[ "$(git --git-dir=../origin.git rev-parse refs/heads/asmith/add-login)" != "${remote_tip}" ]]; then
        fail "rewritten branch: remote branch moved"
    elif git merge-base --is-ancestor "${remote_tip}" HEAD; then
        fail "rewritten branch: HEAD rebased onto its own older copy: ${output}"
    elif ! git merge-base --is-ancestor "${rebased}" HEAD; then
        fail "rewritten branch: HEAD lost the rebased commits"
    elif [[ "${output}" != *"push over it with \`pus --force\`"* ]]; then
        fail "rewritten branch: no hint to push with a lease: ${output}"
    else
        pass "rewritten branch: pointed at a lease push instead of rebasing"
    fi

    expect_pushed "rewritten branch: --force as the hint says" origin.git asmith/add-login --force
    echo

    echo "Pull request branch, rebased on the remote by someone else:"

    # Start a branch whose commits all carry content: an empty commit never counts as held.
    git checkout --quiet main
    git checkout --quiet -b asmith/add-logout
    echo "logout" >logout.txt
    git add logout.txt
    commit "add logout"
    git push \
        --quiet \
        --set-upstream \
        origin \
        asmith/add-logout

    # Rewrite the remote branch the way a scheduled job would, leaving
    # origin/asmith/add-logout on the copy this checkout last saw.
    rewrite_remote_branch() {
        local stale_tip

        stale_tip="$(git rev-parse origin/asmith/add-logout)"
        git checkout --quiet --detach origin/asmith/add-logout
        "$@"
        git push \
            --quiet \
            --force \
            origin \
            HEAD:refs/heads/asmith/add-logout
        git update-ref refs/remotes/origin/asmith/add-logout "${stale_tip}"
        git checkout --quiet asmith/add-logout
    }

    # Rebase onto a main this checkout hasn't pulled, so the copy also carries a main commit.
    git checkout --quiet main
    commit "main moved again"
    git push --quiet origin main
    git reset --quiet --hard HEAD~1
    git fetch --quiet origin
    git checkout --quiet asmith/add-logout
    rewrite_remote_branch git rebase --quiet origin/main

    # Amend the branch's own commit, so its patch no longer matches the remote copy.
    echo "logout v2" >logout.txt
    git add logout.txt
    git \
        -c user.name="test" \
        -c user.email="test@example.com" \
        commit \
        --quiet \
        --amend \
        --no-edit
    expect_pushed "routine copy: --force replaces it" origin.git asmith/add-logout --force

    add_teammate_commit() {
        echo "teammate" >teammate.txt
        git add teammate.txt
        commit "teammate fix"
    }

    rewrite_remote_branch add_teammate_commit
    expect_refused "teammate commit: --force" --force

    git fetch --quiet origin
    expect_refused "teammate commit once fetched: --force" --force
    echo
}

scenarios=(
    "main_checkout_cases"
    "main_branch_cases"
    "remote_ahead_cases"
    "rewritten_branch_cases"
)
scenario_pids=()

# Run the scenarios at once, since each builds its own repo layout, each exiting with its failure count.
for scenario in "${scenarios[@]}"; do
    (
        "${scenario}"
        exit "${failures}"
    ) >"${root}/${scenario}.log" 2>&1 &
    scenario_pids+=("${!}")
done

# Print each scenario's output in order once it finishes, so the report reads as a sequential run would.
for i in "${!scenarios[@]}"; do
    wait "${scenario_pids[i]}"
    failures=$((failures + ${?}))
    cat "${root}/${scenarios[i]}.log"
done

if [[ "${failures}" -gt 0 ]]; then
    echo "${failures} check(s) failed"
    exit 1
fi

echo "All checks passed"
