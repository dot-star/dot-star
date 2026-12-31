---
name: commit
description: Draft single-line commit-message options for the currently staged changes (best first), have the user pick one from a `[cN]` list that shows each subject, then run `git commit -m "<selection>"`. TRIGGER when the user asks for "options"/"choices" for a commit, for "numbered"/"one-liner" commit messages for staged changes, or otherwise asks Claude to draft and commit staged changes in one shot. ALSO TRIGGER when the user accepts a `[c]ommit` follow-up that Claude offered (replies `c`, `cm`, `commit`, or 🚢 mapped to such an option); the accepted offer counts as a request for options, never auto-pick a subject and `git commit -m` directly. SKIP when nothing is staged, when the user is asking only for drafts without committing, or when the user wants a multi-line body (this skill is subject-only).
---

# Commit

Collapse "draft a subject, pick one, commit" into one action for the currently staged changes.

## Preflight

1. Verify cwd is a git repo (`git rev-parse --is-inside-work-tree`).
2. Confirm something is staged. The preflight branches by cwd; cwd is a linked worktree when `git rev-parse --git-common-dir` differs from `git rev-parse --git-dir`, otherwise it's the root checkout.

   ```
   cwd
   ├── worktree
   │   └── git diff --staged --stat
   │       ├── non-empty → proceed to step 3
   │       └── empty
   │           ├── git add -- <path> [<path> ...]
   │           └── re-check staged → proceed, or stop ("nothing staged")
   └── root
       └── git diff --staged --stat
           ├── non-empty → proceed to step 3
           └── empty
               ├── git add -- <path> [<path> ...]
               └── re-check staged → proceed, or stop ("nothing staged")
   ```

   Name every path explicitly, and name only paths this session edited. Never blanket-stage: `git add --update`, `git add --all`, and `git add .` all sweep the whole tree, so the commit silently carries whatever the user changed in parallel (including files they deleted from disk). Ruling out untracked files is not enough; a parallel edit or deletion to a *tracked* file is the common damage.

   Before staging, run `git status --porcelain` and compare it against the paths this session edited. Anything else in that list stops the commit: report those paths and let the user decide, don't fold them in.
3. Read the full staged diff: `git --no-pager diff --staged`. This is the source of truth for what to summarize.
4. Skim recent subjects for voice: `git --no-pager log --max-count=10 --format='%s'`.
5. Re-read `~/.claude/styles/commit-message-style.md` so the drafts match the user's actual style.

## Draft

Produce 6 distinct single-line subjects (over-generate so the true best is in the pool, not just the first thing drafted), then score and rank them with the weighted sheet below, and keep only the top 5 to present.

Score each draft 0, 1, or 2 on every criterion, multiply by the criterion's weight, sum to a total, then sort best-first by total descending. The descending weights keep the earlier criteria dominant (a self-contained subject almost always outranks a merely-tight one), but the continuous total lets a draft that's slightly weaker on one criterion still win when it's far stronger on the rest, which a strict lexicographic tiebreak can't express.

| Weight | Criterion | 2 (full) | 0 (fail) |
| --- | --- | --- | --- |
| ×5 | **Self-contained** | a reader who hasn't seen the diff understands what changed from the subject alone ("Reject uploads larger than 10 MB") | opaque without the diff ("Update handler") |
| ×4 | **Names the concrete thing** | the specific behavior ("Raise the upload limit") | a vague category ("Adjust upload settings") |
| ×3 | **Intent over mechanism** | what changed and why: the property it buys ("Draw timer in fixed-width font") | the means it picked ("Set timer font to Menlo"); where it landed, locational filler like "in Principles" |
| ×2 | **Imperative, verb-first** | `Add`, `Prefer`, `Fix` | `Note`, `Adds` |
| ×1 | **Tightest phrasing** | no slack left without losing specificity | padded with words the diff already carries |

On a tie in total, break it toward the higher self-contained score, then the higher concrete-thing score. Score honestly: don't inflate a draft to pad the pool, a 4-way tie at the top means the drafts aren't distinct enough, so revise before ranking.

Lead at least one presented draft with `Fix ` when the diff repairs broken behavior, so a scan of `git log` finds every fix by its first word. Keep it in the list whatever it scores: when no `Fix ` draft ranks into the presented set (the top 5 here, the top 3 on a worktree menu), swap the best one in for the lowest-ranked draft.

Each subject must:

- Use imperative mood, capitalized first word (`Add`, `Fix`, `Update`, `Move`, `Allow`, `Enable`, `Replace`, `Rename`, `Clean up`, etc).
- Have no trailing period.
- Have no conventional-commits prefix (no `feat:`/`fix:`/`chore:`).
- Stay under 70 characters.
- Use backticks only when the literal token is the point.
- Avoid em dashes anywhere.
- Be genuinely different from the others: vary the framing, not just the wording. Three rewordings of one angle ("Add test for X", "Cover X", "Reproduce X") count as one draft.
- Lead a test committed ahead of its fix with `Add test that reproduces <bug>`, naming the bug in the terms the fix's subject uses, so the pair reads as one story (`Add test that reproduces checkout failing on empty cart`, then `Skip empty carts at checkout instead of failing`). Never write `Add failing test`: the next commit makes "failing" false.

## Pick

Skip Draft and Pick when the user's reply already names a draft: a `c<N>`, `p<N>`, or `L<N>` reply (or its number-first form, `<N>c`) to a worktree menu picks the `[cN]` subject rendered under that menu's commit row. Take that subject verbatim and go straight to Commit; re-listing would ask a question they've answered. Only a bare `c` (or any other unnumbered commit request) gets the list below.

Skip Draft and Pick too when the style guide fixes the whole subject (`Prune done todo`). Take that subject verbatim and go straight to Commit.

- Render the top 5 drafts as a 💾 `[cN]` tree in chat, best-first, each row its token then its full subject (`├─ **`[c1]`** Reject uploads larger than 10 MB`).
  - Never render a token without its subject (`[c1] (commit with draft 1)`), or as a second list restating a numbered one.
- Stop and wait for the user's reply.
- Don't route them through `AskUserQuestion`: it caps a question at 4 options, so 5 don't fit.
- The user picks with `c<N>` or a bare `<N>`, or with `<N> iter` to refine draft N before committing.

## Commit

Run `git commit -m "<selection>"` with the user's pick verbatim. Don't amend, don't add a body, don't append trailers, and never pass `--all`/`-a` (it re-stages the whole tree at the last step, undoing the explicit staging from the preflight). If the commit fails (e.g. pre-commit hook), surface the error verbatim and stop; don't retry with `--no-verify`.

## Follow-up

After the commit lands, branch on cwd (worktree when `git rev-parse --git-common-dir` differs from `git rev-parse --git-dir`, otherwise root):

- **Worktree:** offer the next step as an inline bracket-prefix choice: **`[p]romote`** (fast-forward the default branch to this branch tip and keep the worktree to keep working, via the `worktree-promote` skill), **`[L]and`** (promote and tear down, via `worktree-done`), **`[x]`** (land, then mark the session for prune and close it, per the `x` rule in `~/.claude/CLAUDE.md`), or keep iterating. The three share a first step; `[p]romote` keeps the worktree, `[L]and` removes it, `[x]` removes it and closes the session. Don't auto-run any of them; wait for the user's pick.
- **Root:** no promote/land follow-up; the commit is already on the working branch.
