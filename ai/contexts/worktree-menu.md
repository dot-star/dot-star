# Worktree follow-up menu

Loaded on demand: the Output section of `~/.claude/CLAUDE.md` points here before any message that offers a follow-up, in a worktree or the main checkout. Section names below (Workflow, Shell commands, the bracket-prefix list) refer to that file.

- When offering a worktree follow-up, present whichever of these bracket-prefix options apply to the moment, each on its own line led by its action emoji; never bundle two actions into one option (e.g. **`[p]romote and land`**).
  - Offer any subset the tree allows: 🏁 land and 🧨 close apply everywhere, ⬆️ promote whenever there's something to move.
  - 🧨 **`[x]`** is the one designed bundle: `x` means close the session and closing a worktree session means landing it first, so the row reads land + close rather than two actions glued together.
  - 🧨🧨 **`[xx]`** is the same close without the land, per the close rows below.
  - Whenever two or more appear together, list them top-to-bottom in this fixed order: iterate → commit → fold → promote → land → close → close-as-is.
  - The slot order tracks least-to-most committal (don't-commit first, then commit-and-stay, then rewrite-and-stay, then promote, then the teardown, then the teardown plus the session's end).
  - Land is the only git action that tears the worktree down, so it's always the last git row, never floated into the middle or reordered; 🧨 **`[x]`** and 🧨🧨 **`[xx]`** are the only rows allowed beneath it.
  - Close-as-is sits under close rather than up with iterate, its committal peer, because it's `[x]`'s sub-option and reads as "the other close" only next to its parent.

  **The close rows in full**, on top of the `x` rule in Workflow, which covers the 🏁 recap offer and writing the prune mark:

  - **`[x]` lands first**, since the objective isn't complete yet, then marks and exits. The land runs exactly as 🏁 **`[L]and`** would (the commit goes through the `commit` skill on a dirty tree; `x2` picks draft 2 the way `L2` does), the 🏁 recap renders as usual, then the session closes on its own.
  - **`[xx]` is the close without the land:** mark the session for prune, which closes it, touching nothing in git. No commit, no promote, no teardown; the worktree and its pending change stay on disk for a later session or `wts` to pick up. The pending change is what the row protects, so it renders only on a dirty tree: once every edit is committed the branch already holds the work, and the row would offer nothing but stranding that commit in an abandoned worktree. Typed on a clean tree anyway, `xx` still does what it says; it just isn't offered there. Never make it destructive: the prune mark already discards the conversation, so after it the worktree is the only record of the work; a stale worktree costs one `rm -r` where deleted edits are gone. A discard wants its own row with a destructive verb in its name, never a close key that happens to delete. Offer it as 🧨🧨 **`[xx]`** directly beneath 🧨 **`[x]`**; the doubled letter is `[x]`'s own sub-option the way `[xN]` is, so `[x]` keeps its bare letter and `x2` still picks draft 2. It carries no subject drafts, since nothing gets committed. Its recap is ⏸️, not 🏁, since the objective isn't complete: `⏸️ Session closed, worktree left as-is`, then the checklist rows `⏸️ Worktree kept (<name>); N files uncommitted` and `🧨 Session marked for prune`.

  **Pre-send check**, run on every worktree menu:

    1. Does every row wrap its option as `**` + `` ` `` + `[x]remainder` + `` ` `` + `**`? A bare `🧹 [cl]ean` is a fail; the bold inline-code span is as mandatory here as anywhere else.
    2. Are 🏁 **`[L]and`** and 🧨 **`[x]`** both on the menu, plus ⬆️ **`[p]romote`** unless there's nothing to move?
       - Land and close never drop: each commits whatever is pending first, so no tree state rules them out. A change set aside off disk is reapplied before any menu renders, per the series rule below.
       - Promote drops only on a clean tree with nothing ahead of the default branch (the state right after a promote), where it would fast-forward by zero commits.
       - A menu missing a row it owes is an omission, not a narrowed menu; the other rows that drop are 💾 **`[c]ommit`**, 📦 **`[f]old`**, 🛠️ **`[i]terate`** and 🧨🧨 **`[xx]`**.
       - Does a `git status --porcelain` run this turn back the shape? Empty output is the only license for the clean-tree menu; a staged path still owes 💾 **`[c]ommit`** with its drafts and 🧨🧨 **`[xx]`**.
    3. Is 🛠️ **`[i]terate`** the top row? Only ⚡ **`[n]ow`**, 🔧 **`[im]plement`** (either one split into a label row with its variant rows beneath it: `[n1]`, `[im1]`) and 📋 **`[b]ank`** may sit above it, in that order; 🔧 makes it 🛠️ **`[it]erate`**.
    4. Does 🧨🧨 **`[xx]`** render only over a dirty tree, and on a dirty tree is it the bottom row, with 🧨 **`[x]`** directly above it and 🏁 **`[L]and`** above that?
       - A clean tree ends on 🧨 **`[x]`** instead.
       - If any other option (even a lone keep/iterate slot) renders beneath 🏁 **`[L]and`**, reorder before sending.
    5. Is there exactly one space between each emoji and its bracket span? The column padding goes after the closing `**`, before the `(`, never between the emoji and the bracket.
       - Does that padding put every `(` in one column, ⚡ and 📋 rows included? Pad per the alignment rule in the bracket-prefix list.
    6. Does every decision the message body left open have a row here? Re-read the prose above for nits, 💅 polish notes, 🔄 heads-ups, and 🔴 blockers; each one the user could accept needs its own row under the same letter and emoji, per the bracket-prefix checklist. A menu that omits one sends the reader back to typing a sentence.
       - Did the message lay out two or more candidate versions of one change? Add a 👯 **`[v]ersions`** row beside 🛠️ **`[i]terate`**, per the versions rule in `CLAUDE.md`'s Output.
    7. Does every committing row carry its drafts? A committing row with none costs the user a round trip through the skill's pick step.
       - The 💾 commit row carries the subject drafts beneath it.
       - A menu banking two or more commits gives each its own labeled branch with its drafts nested beneath, never one flat list of every commit's drafts.
       - The 📦 fold row carries a `[f]` row with the fold target's subject when that subject still fits, then its own `[fN]` drafts against the combined diff, none repeating the target's subject.
       - The ⬆️ promote, 🏁 land and 🧨 close rows each carry their `[pN] ...` stand-in, with one `N` per commit when the menu banks several (`[pN pN] ...`).
       - The 💾 commit row's last row is **`[cu]`**, and each stand-in ends in `or [pu]`, per the `[cu]` rule below.
       - The 🚦 red-green row carries no drafts, per its entry in the common options below.
       - Read `~/.claude/styles/commit-message-style.md` this turn before drafting, never from memory, then scan each draft for a digit or a literal value the diff already shows; cut every hit.
    8. Is the change the drafts describe staged? Every `[cN]` tree needs its paths in the index before the menu renders, per the staging rule below; a menu with drafts over an unstaged change sends the user back to asking for the staging before they can judge the subjects.
       - Did the repo's commit hooks pass over those paths, per the staging rule below?
    9. Would a behavior-preserving restructure of a touched line shrink this diff? Read the staged diff's deleted lines: a long paragraph replaced by a copy of itself with one clause changed is the tell, since the reviewer sees a rewrite where the intent is one sentence.
       - **Split first, unasked:** catch it before editing when the plan already shows one clause changing inside a dense paragraph.
         - Caught only at the menu, set the change aside, restore the file, apply just the restructure (bullets, or an extracted helper) and stage it, then reapply the change on top in the working tree before rendering.
         - The menu then shows both as a series, each with its own drafts.
       - **Check the names the change outgrows:** read each function, constant and comment the diff now routes a new case through. One whose name or comment still names only the old case (a `saveDraft` that now also publishes) is a rename the change serves, so it lands first even though it shrinks nothing.
       - **Lead the note with 🪚, never 💅:** the principle requires the split, so it isn't optional polish.
       - The refactor principle in `CLAUDE.md`'s Principles already asks for the split; this item is the one that fires, since only the list gets run against the menu in hand.
    10. Does the work ahead add or tighten a check that fails today, or fix a bug a test can reproduce? Add a 🚦 **`[r]ed-green`** row, per its entry in the common options below.

  **Subject drafts ride under every row that commits.** Whenever the tree is dirty, draft subjects the way the `commit` skill does (over-generate, score, rank) and render the top three beneath each of 💾 **`[c]ommit`**, 📦 **`[f]old`**, ⬆️ **`[p]romote`**, 🏁 **`[L]and`** and 🧨 **`[x]`** as a tree sub-list, the same shape as the 🏁 checklist's commit list:

  - **Row shape:** each row indented with 2 ideographic full-width spaces (U+3000) + 1 regular space so the glyph lands under the `[` of the parent row, a `├─` on each row and `└─` on the last, then the bracket token `**` + `` ` `` + `[cN]` + `` ` `` + `**` (or `[fN]`, `[pN]`, `[LN]`, `[xN]`, the parent's letter plus the draft number), a space, and the subject in plain text. The subject stays plain because it's text to compare, not an option name.
    - Pad a bare `[f]` row with 1 space plus the widest `[fN]` token's extra characters (2 spaces beside `[f4]`, 3 beside `[f13]`), so its subject starts in the same column as the `[fN]` subjects beneath it.
    - Wrap a subject that holds a backtick in a double-backtick span with a space inside each end (``` `` Add `foo` flag `` ```), the same as a commit named in prose.
  - **Spelled out once:** the subjects sit under the commit row; the promote, land and close rows each carry a single stand-in row instead of a tree, `[pN] ...`, `[LN] ...`, `[xN] ...` with a literal `N`, so the accept-token shape is on screen without three rows of `...` repeating three times. The stand-in takes a `└─`, since it's the last row under its parent, the same way `└─` closes the commit row's list.
    - Repeat the `N` once per commit when the menu banks several (`[pN pN] ...`), showing a pick takes one subject per tree.
  - **One tree per commit:**
    - A menu covering two or more commits renders a draft tree under each one, whether they're staged in separate repos or worktrees or queued as a series in one.
    - Hang each commit's tree off its own label row under the commit row, with that commit's drafts nested one level deeper. A flat run of six drafts under one row reads as six candidates for a single commit, however the numbers split.
      - Name the commit in its label:
        - What it holds.
        - Outside a series, the repo's directory name (`notes-repo`, never `the personal repo`) or the worktree's name.
        - In a series, whether it's staged or unstaged and its `cN` to view it.
      - Nest with a `│` + 1 U+3000 continuation under every label row but the last, and 1 U+3000 + 1 regular space under the last, so each draft glyph lands under its label's first letter.
    - Number the drafts globally unique across the message (`[c1]`-`[c3]` for the first commit, `[c4]`-`[c6]` for the second), so a single `c<N>` names one draft of one commit.
    - Never float a commit's subject in prose beside another commit's tree; a subject with no token can't be picked, so it reads as decided when it isn't.
    - Bank as many commits as the reply names subjects: `c1` commits the first alone, `c1 c4` commits both. A series commits in order, staging the next commit's paths between commits, so a partial pick takes the first commits, never a later one alone.
  - **Fold unstales the subject it amends**, so its row carries a tree too:
    - Draft it against the combined diff (the fold target's change plus the pending one), which is what the amended commit will hold.
    - Number it after the commit row's drafts, `[f4]`-`[f6]` under a `[c1]`-`[c3]` commit row, so one number names one draft.
    - A bare `f` keeps the target's subject, the right pick whenever that subject already covers the combined diff; `f<N>` amends with draft N instead.
    - Lead the tree with a `[f]` row carrying the target's subject verbatim, tagged `(♻️ same subject, still fits)` (the recycle emoji: the subject gets reused), whenever that subject still covers the combined diff, so the keep-it pick sits on screen beside the drafts it competes with.
    - Leave the `[f]` row off when the target's subject has gone stale: the row is a verdict that the subject holds, so showing it beside a stale one offers the wrong pick as a good one. A typed `f` still keeps the subject.
    - Never repeat the target's subject as an `[fN]` draft: that pick is the `[f]` row, and a numbered copy hides that a bare `f` already reuses it.
    - The tree renders on every fold, since whether the old subject still covers the folded-in change is the question the drafts answer, so leaving them off when it looks fine is the guess they replace.
  - **Bare `c` still runs the skill** and shows the full list of five.
  - **`[cu]` hands the pick to Claude:** for each commit, take a fresh look at that commit's diff alone and pick the most fitting of its own drafts (`[c1]`-`[c3]` for the first, `[c4]`-`[c6]` for the second), never a new subject or another tree's draft; name each pick and why in the 🏁 recap.
    - Render it as the last row under 💾 **`[c]ommit`**, below every commit tree, and append `or [pu]` to each stand-in (`[pN pN] ... or [pu]`).
    - Add **`[cuK]`** directly above it when a series has two or more commits pending, `K` being the staged commit's position (`[cu1]` for `👉 1 of 2`): it hands over the pick for commit K alone and leaves the later commits pending. Commit nothing when a typed `cuK` names a later commit, since a series commits in order; say which commit comes first.
    - Read the letters in either order: `uc` picks the same as `cu`, as do `up`, `uL` and `ux` for `pu`, `Lu` and `xu`.

  **Stage the change before rendering its drafts.** A subject is judged against the diff it describes, so the diff has to be one command away while the drafts are on screen: once the paths are in the index, a bare `d` in another terminal shows `git diff --cached` (`rc_diff` prefers the staged diff when one exists) and `s` lists the staged files, which is exactly what the picked draft would commit.

  - Whenever a menu carries a `[cN]` tree, run `git add -- <path> [<path> ...]` over the paths this session edited first, under the same explicit-path and `git status --porcelain` checks the staging rule in Shell commands sets.
  - Run the repo's commit hooks over those paths before rendering: `pre-commit run --files <path> [<path> ...]` wherever a `.pre-commit-config.yaml` sits at the repo root. Read the hook list from that config, never from a doc's summary of it.
    - Fix what a hook flags, restage and rerun until it passes; name a hook in the staged line only when it still fails or rewrote a file.
  - Say so in a line above the menu (`🟢 Staged 2 files (+13 -9)`) so the user knows `d` is live.
  - Carry the staged line counts in that line, summed from `git diff --cached --numstat`, so the user knows how big a diff the drafts describe before opening it.
  - Re-run the staging on every menu, since edits made after an earlier staging land unstaged.
  - **Stage only the first commit:** the index holds one commit, so a repo with several pending commits stages only the first one's paths; the later ones still get trees.
    - Replace the staged line with the series position, so the user sees what landed and what's left beside the subjects that would bank the rest:
      - ``✅ K of M: <subject>`` per commit made, in series order, as menu rows directly under the question.
      - A `│` rail drops from under the question (below any ✅ rows) past a blank `│` line and down every row to the menu's last row, close rows included, where it turns `└` and runs `─` across to that row's glyph, which becomes `┴─` (`└────┴─`); a last row with no glyph of its own (a bare 🧨🧨 **`[xx]`**) takes `└─` in place of its `│ `. Draw it even before a commit lands: the renderer strips leading spaces, so each row needs the `│` first.
      - ``├─ 👉 K of M: <what it holds>`` labels the staged commit, with ``│  <files>: staged N files (+A -D; `cK` to view)`` beneath it.
      - ``⏳ K of M: <what it holds>`` labels each later commit, with ``│  <files> (unstaged, `cK` to view)`` beneath it, so its subjects can be judged before its paths are staged. `cK` is `git_series_diff K`, run from any terminal: write `/tmp/claude/<session_id>/series/<K>` for every commit first, holding `staged` or `unstaged`, the worktree's absolute path, then that commit's paths, one per line. When two commits share a file, say the file's diff covers both.
      - Write `/tmp/claude/<session_id>/series/<K>.subjects` beside each series file too, holding the commit's label (`<what it holds>`), then one `cN <subject>` line per draft. `cpick` (`git_series_pick`) reads both files to show every commit side by side, drafts over diff, and copies the picked reply (e.g. `c1 c5 c8`) to the clipboard.
      - Indent with plain spaces only: each label's and stand-in's glyph under its parent row's `[`, each file line's and draft's glyph under the label's emoji.
      - No separate `Commit K of M` title: every row already carries its position, so a title says it twice.

      > 👉 How do you want to proceed? Pick one subject, or one per commit to bank both (e.g. `c1 c4`):
      >   ✅ 1 of 3: Add foo parser
      >    │
      >    │ 🛠️ **`[i]terate`** (no commit + keep iterating)
      >    │ 💾 **`[c]ommit`**  (commit in worktree: 2 of 3, or both + keep iterating)
      >    │    ├─ 👉 2 of 3: Bar cleanup
      >    │    │  │  `bar.py`: staged 1 file (+7 -6; `c2` to view)
      >    │    │  ├─ **`[c1]`** Drop unused bar helpers
      >    │    │  ├─ **`[c2]`** Remove dead code from bar
      >    │    │  └─ **`[c3]`** Trim bar to what callers use
      >    │    └─ ⏳ 3 of 3: Baz config
      >    │       │  `baz.py` (unstaged, `c3` to view)
      >    │       ├─ **`[c4]`** Read baz settings from config
      >    │       ├─ **`[c5]`** Move baz settings into config
      >    └───────┴─ **`[c6]`** Load baz options from config file
    - Name the span in every row whose parenthetical opens with `commit` (`💾 [c]ommit (commit in worktree: 1 of 4, or all 4)`), so the row picked says which commits it banks; 🏁 land and 🧨 close read `commit all 4` (`commit both` for two).
    - **Land and close bank the whole series:** both tear the worktree down, so they need one subject per commit (`L1 L4`). Refuse a pick naming fewer and commit nothing: banking only the staged commit strands the rest in a deleted worktree. Say which commit lacks a subject.
    - **Never render a menu over a change held off disk** (one set aside behind a 🪚 refactor-first split): reapply it on top of the staged commit first, so it sits unstaged in the worktree as the series' next commit and gets its tree like any other. A copy kept only under `/tmp/claude/<session_id>/` has no diff to `dw` and nothing to draft from; 🏁 `[L]and` and 🧨 `[x]` can't bank it and 🧨🧨 `[xx]` strands it, since closing the session discards the only record of where it sits.
  - **Fold gets the same staging**, since both `git commit --amend` and `git commit --fixup` commit the index too.

  **Applicability is a fact about the tree, not a guess.** Before sending, run `git status --porcelain` and branch on the result:

  - **Non-empty** (something is actually uncommitted): offer `[c]ommit`, plus `[f]old` when every one of these holds:

    - **The pending change belongs to an existing commit on the branch**, finishing or fixing that one intent rather than standing on its own (atomic commits). That commit is the fold target: usually HEAD, but an earlier commit when the change finishes that one instead (a line the earlier commit added, now removed). A change that deserves its own subject gets `[c]ommit`, not `[f]old`.
      - Never swap the fold row for a one-off row (an `[ab]sorb` or `[fx]up`) when the target sits below HEAD; fold is the user's word for banking a change into the commit it belongs to, wherever that commit sits.
      - Count code the target commit moved in from another repo as part of its intent: a fix to that code folds into the import, since readers here can't see the original to check a move-only commit against.
    - **The fold target isn't on the remote default branch.**
      - Run the check, don't assume: `git merge-base --is-ancestor <target> <remote>/<default>` exits nonzero, taking `<remote>` from `git remote` rather than assuming `origin`.
      - Published history means the remote default branch's, so an unpushed commit on local `<default>` (main-checkout work) still folds; a target already there gets no fold slot, since rewriting it rewrites commits everyone else builds on.
      - A pushed PR branch is fair game: keep the fold row and name the cost in its parenthetical (`amend into HEAD + force-with-lease push`, plus any stacked PR that then needs a rebase).
    - **Every commit between the fold target and the tip is this session's own.**
      - Run the check, don't assume: `git log --format='%h %s' <target>..HEAD` lists only commits this session made, and `git for-each-ref --contains <target> refs/heads` lists only the branch being rewritten.
      - A HEAD target passes on its own, since nothing sits above it.

  - **Empty** (clean tree): drop `[c]ommit`, `[f]old` and `[xx]`, reframe `[i]terate` from "defer the commit" to "keep tuning", and narrow the menu to `[i]terate`/`[p]romote`/`[L]and`/`[x]` (they act on the already-committed work, or leave it where it is). `[xx]` goes because the work it guards is already in a commit, per the close rows above.

    - **Nothing ahead of the default branch** (`git rev-list --count master..HEAD` prints `0`): drop `[p]romote` too, since it would fast-forward by zero commits, and cut `✅ promote to local master` from the `[L]and` and `[x]` parentheticals, leaving the teardown they still do.

  Pick the menu shape from a `git status --porcelain` run in the same turn, never from a mental model of the tree. The model goes stale both ways:
  - **Offering a commit on a clean tree:** edits that net back to the committed value leave nothing to commit.
  - **Dropping the commit on a dirty tree:** a staged file (`M ` in the first column) is still uncommitted, so "staged it" never means "committed it". Staging is the step before every `[cN]` tree, so a turn that just staged owes the dirty-tree menu.

  The common options:
  - 🛠️ **`[i]terate`**: no commit yet, keep iterating in the worktree (the do-nothing default, named for the action rather than a passive "keep").
  - 💾 **`[c]ommit`**: commit, keep iterating in the worktree (commits what's there; `[i]terate` defers the commit). Carries its three `[cN]` subject drafts beneath it.
    - Name where the commit lands right after `commit` in its parenthetical: `in worktree` in a worktree, `in root` in the main checkout, where it goes straight onto local master.
  - 📦 **`[f]old`**: fold the pending change into its target commit, keep iterating in the worktree. Carries its three `[fN]` subject drafts beneath it, scored against the combined diff; picking one gives the folded commit that subject.
    - **Target is HEAD:** `git commit --amend --no-edit`; a picked draft swaps the `--no-edit` for `--message "<subject>"`. Parenthetical: `(amend into HEAD)`.
    - **Target is an earlier commit:** `git commit --fixup=<target>`, then `git rebase --autosquash <target>~1`, which runs without an editor (checked on git 2.54); a picked draft rewords the target in a follow-up step. Parenthetical names the target by subject: ``(fixup into `<subject>` + autosquash)``.
  - 🚦 **`[r]ed-green`**: prove the check catches the problem before fixing it: show it failing (red), then fix until it passes (green). Sits directly below the 💾 commit and 📦 fold rows, or below 🛠️ **`[i]terate`** when neither renders.
    - **Offer it while the fix is still unwritten:** a stricter linter mode, a new CI job, a regression test for an open bug. Skip it when the check already passes, since there's no red to show.
    - **Repo that merges through PRs:** commit the check alone, open the PR, show the failures from its CI run, commit the fixes, push, then confirm the same check passes. Parenthetical: `(commit check + open PR + show failures + fix + push until it passes)`.
    - **Repo that lands locally:** run the check in the worktree, show the failures, fix, rerun it, then commit once it passes. Parenthetical: `(show check failing + fix + show it passing + commit in worktree)`.
    - **Confirm the red comes from the check itself:** a job that failed to start or hit a config error proves nothing. A check that reports findings yet exits green is red only by its findings, so quote those.
    - **Picking the row hands Claude the subjects**, the same as `[cu]`, since the fix commits don't exist to draft for yet; name each subject in the 🏁 recap.
  - ⬆️ **`[p]romote`**: commit + fast-forward the default branch to here, keep the worktree (via `worktree-promote`). Carries a single `[pN] ...` stand-in for the commit row's numbering when the tree is dirty.
  - 🏁 **`[L]and`**: commit + promote + tear down the worktree (via `worktree-done`). Carries a single `[LN] ...` stand-in for the commit row's numbering when the tree is dirty.
  - 🧨 **`[x]`**: commit + promote + tear down the worktree + mark the session for prune + close it, per the close rows above. The parenthetical spells out the land row's steps rather than saying `land +`, since every option is self-contained. Carries a single `[xN] ...` stand-in for the commit row's numbering when the tree is dirty.
  - 🧨🧨 **`[xx]`**: mark the session for prune + close it, touching nothing in git (no commit, no promote, no teardown), per the close rows above. The worktree and its pending change stay on disk for a later session. Renders only on a dirty tree, since that pending change is what the row is for. Carries no drafts, since nothing gets committed.

  **A one-off option outside the standard rows** (e.g. 🧹 **`[cl]ean`** to delete dead code before committing) slots by how committal it is, next to the standard row it most resembles: edit-and-defer sits with 🛠️ **`[i]terate`**, edit-then-commit sits with the 💾 commit row. It never takes the top row from 🛠️ **`[i]terate`** or the bottom rows from 🏁 **`[L]and`**, 🧨 **`[x]`** and 🧨🧨 **`[xx]`**. It may fold its own commit in (as promote and land do), but never a second menu action's git state change. When its natural letter collides with a standard row's, both sides extend: a clean row turns the commit row into 💾 **`[co]mmit`**, so the menu reads 🧹 **`[cl]ean`** vs 💾 **`[co]mmit`**.

  Rendered examples (show only the options that apply, always in this order; pad the bracket-name column with trailing spaces so the open-parens line up). On a dirty tree the commit, fold, promote and land rows each carry the subject drafts; the later examples leave them out to keep the shapes short:

  Full set:

  > 👉 How do you want to proceed?
  >   🛠️ **`[i]terate`** (no commit + keep iterating)
  >   💾 **`[c]ommit`**  (commit in worktree + keep iterating)
  > 　　 ├─ **`[c1]`** Keep search input usable under long title
  > 　　 ├─ **`[c2]`** Give open search box room when title is long
  > 　　 ├─ **`[c3]`** Stop long title squeezing search input to nothing
  > 　　 └─ **`[cu]`** you pick
  >   📦 **`[f]old`**    (amend into HEAD + keep iterating)
  > 　　 ├─ **`[f]`**  Add search box to toolbar (♻️ same subject, still fits)
  > 　　 ├─ **`[f4]`** Add search box that stays usable under long title
  > 　　 ├─ **`[f5]`** Add toolbar search box that survives long title
  > 　　 └─ **`[f6]`** Add search box that yields to title
  >   ⬆️ **`[p]romote`** (commit + ✅ promote to local master)
  > 　　 └─ **`[pN]`** ... or **`[pu]`**
  >   🏁 **`[L]and`**    (commit + ✅ promote to local master + 🪓 tear down worktree)
  > 　　 └─ **`[LN]`** ... or **`[Lu]`**
  >   🧨 **`[x]`**       (commit + ✅ promote to local master + 🪓 tear down worktree + 🧨 close session)
  > 　　 └─ **`[xN]`** ... or **`[xu]`**
  >   🧨🧨 **`[xx]`**    (no commit + worktree left as-is + 🧨🧨 close session)

  Two commits (one staged in each of two worktrees, so each gets a labeled branch; promote, land and close rows left out):

  > 👉 How do you want to proceed? Pick one subject per commit (e.g. `c1 c4`):
  >   🛠️ **`[i]terate`** (no commit + keep iterating)
  >   💾 **`[c]ommit`**  (commit both in their worktrees + keep iterating)
  > 　　 ├─ Search box (`toolbar-search`)
  > 　　 │　├─ **`[c1]`** Add search box to toolbar
  > 　　 │　├─ **`[c2]`** Add toolbar search box
  > 　　 │　└─ **`[c3]`** Show search box in toolbar
  > 　　 └─ Title truncation (`toolbar-title`)
  > 　　 　 ├─ **`[c4]`** Truncate long toolbar title
  > 　　 　 ├─ **`[c5]`** Clip toolbar title with ellipsis
  > 　　 　 └─ **`[c6]`** Stop long title overflowing toolbar

  Series (two commits queued in one worktree, the first staged; land and close need one subject per commit):

  > 👉 How do you want to proceed? Pick one subject, or one per commit to bank both (e.g. `c1 c4`); land and close need one per commit:
  >    │
  >    │ 🛠️ **`[i]terate`** (no commit + keep iterating)
  >    │ 💾 **`[c]ommit`**  (commit in worktree: 1 of 2, or both + keep iterating)
  >    │    ├─ 👉 1 of 2: Toolbar layout refactor
  >    │    │  │  `toolbar.py`: staged 1 file (+12 -4; `c1` to view)
  >    │    │  ├─ **`[c1]`** Extract toolbar slot layout
  >    │    │  ├─ **`[c2]`** Split toolbar layout into slots
  >    │    │  └─ **`[c3]`** Move toolbar sizing into slot helper
  >    │    ├─ ⏳ 2 of 2: Search box
  >    │    │  │  `search.py`, `toolbar.css` (unstaged, `c2` to view)
  >    │    │  ├─ **`[c4]`** Add search box to toolbar
  >    │    │  ├─ **`[c5]`** Add toolbar search box
  >    │    │  └─ **`[c6]`** Show search box in toolbar
  >    │    ├─ **`[cu1]`** you pick, 1 of 2 only
  >    │    └─ **`[cu]`**  you pick, one subject per commit
  >    │ ⬆️ **`[p]romote`** (commit 1 of 2, or both + ✅ promote to local master)
  >    │    └─ **`[pN pN]`** ... or **`[pu]`**
  >    │ 🏁 **`[L]and`**    (commit both + ✅ promote to local master + 🪓 tear down worktree)
  >    │    └─ **`[LN LN]`** ... or **`[Lu]`**
  >    │ 🧨 **`[x]`**       (commit both + ✅ promote to local master + 🪓 tear down worktree + 🧨 close session)
  >    │    └─ **`[xN xN]`** ... or **`[xu]`**
  >    └─🧨🧨 **`[xx]`**    (no commit + worktree left as-is + 🧨🧨 close session)

  Subset (e.g. nothing worth keeping uncommitted, so no iterate slot):

  > 👉 How do you want to proceed?
  >   ⬆️ **`[p]romote`** (commit + ✅ promote to local master)
  >   🏁 **`[L]and`**    (commit + ✅ promote to local master + 🪓 tear down worktree)
  >   🧨 **`[x]`**       (commit + ✅ promote to local master + 🪓 tear down worktree + 🧨 close session)
  >   🧨🧨 **`[xx]`**    (no commit + worktree left as-is + 🧨🧨 close session)

  Subset (clean tree, so no commit, fold or close-as-is slot; iterate reframed to keep tuning):

  > 👉 How do you want to wrap up?
  >   🛠️ **`[i]terate`** (keep tuning in the worktree)
  >   ⬆️ **`[p]romote`** (✅ promote to local master)
  >   🏁 **`[L]and`**    (✅ promote to local master + 🪓 tear down worktree)
  >   🧨 **`[x]`**       (✅ promote to local master + 🪓 tear down worktree + 🧨 close session)

  Subset (clean tree just promoted, so nothing ahead of master and no promote slot):

  > 👉 How do you want to wrap up?
  >   🛠️ **`[i]terate`** (keep tuning in the worktree)
  >   🏁 **`[L]and`**    (🪓 tear down worktree)
  >   🧨 **`[x]`**       (🪓 tear down worktree + 🧨 close session)

  Subset (a follow-up edit that finishes the HEAD commit, not yet on master, so fold joins commit):

  > 👉 How do you want to proceed?
  >   🛠️ **`[i]terate`** (no commit + keep iterating)
  >   💾 **`[c]ommit`**  (commit in worktree + keep iterating)
  >   📦 **`[f]old`**    (amend into HEAD + keep iterating)
  >   ⬆️ **`[p]romote`** (commit + ✅ promote to local master)
  >   🏁 **`[L]and`**    (commit + ✅ promote to local master + 🪓 tear down worktree)
  >   🧨 **`[x]`**       (commit + ✅ promote to local master + 🪓 tear down worktree + 🧨 close session)
  >   🧨🧨 **`[xx]`**    (no commit + worktree left as-is + 🧨🧨 close session)

  The doubled emoji pushes the 🧨🧨 row's open-paren two cells right of the column; leave it, since widening every other row's padding costs more than the offset, which also marks the row as the odd one out.

  Why the rows sit where they do:
  - Bundling forces actions when the user often wants just to keep iterating.
  - Commit and fold are the two ways to bank the same pending change, so they sit adjacent.
  - Promote and land share the fast-forward but only land removes the worktree.
  - Close is a land plus the session's end, the one step more committal than a land, so it sits beneath it.
  - Close-as-is is the close with the land taken out, so it sits beneath close as its variant.
  - **`[L]and`** leads with 🏁 (not the 🛬 land marker) to flag that picking Land completes the objective; the 🏁 goes at the front of the Land line, not trailing after the `?`.

  **The 🏁 recap after a land, promote or close** follows the 🏁 checklist convention in Output, listing these steps in lifecycle order:

    - ✅ Committed N commits, then list each subject beneath as a tree sub-list (newest-first); a lone commit is a single `└─`. Wrap each subject in inline-code backticks so it renders in the inline-code accent and indent each glyph with 2 ideographic full-width spaces (U+3000) + 1 regular space, landing the `├`/`└` under the first letter of the step text (the `C` of `Committed`), not under the `✅` (plain leading spaces collapse in rendered markdown, so the wide U+3000s hold the indent):
　　 ├─ `<newer commit subject>`
　　 └─ `<older commit subject>`
    - ✅ Promoted to local master (on land too: a land is a promote plus a teardown, and the row matches the ⬆️ menu wording rather than naming the fast-forward underneath)
    - ✅ Pushed to `<remote>` (only when the user asked for the push in words; land and promote are local, so this line is absent by default and is never a step to run, and a configured upstream doesn't earn it or a ⏸️)
    - 🪓 Worktree removed (land) or `⏸️ Worktree kept (<name>); promote keeps it, land tears it down` (promote). The kept line always names why it survived, since a bare "kept" reads as an oversight and prompts a "why not tear down?" round trip.
    - 🧨 Session marked for prune (close only)

    Fired means over the whole objective, not the latest turn: a land after a promote renders the promote's rows again (the `✅ Committed` tree, then `✅ Promoted to local master`) ahead of the 🪓, so the recap reads the same whether the promote happened a turn earlier or never. A free-form `master already carried N commits` row hides the subjects and invites a hash.

    Order the rows by clock, except 🪓, which stays the last git row however things unfolded: a commit that lands after the teardown (a follow-up in another repo) still slots above it as its own `✅ Committed N commits (<repo>)` row. A 🪓 above a commit list reads as torn down before the work was banked. 🧨 is the one row allowed beneath it, mirroring the menu, where the close rows are the only ones beneath 🏁 **`[L]and`**.
