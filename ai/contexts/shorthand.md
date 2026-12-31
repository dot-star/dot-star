# Shorthand

Loaded on demand: the `inject_shorthand_meaning.py` hook matches every prompt against this file and injects the entry it matches, so add or edit a token here, never in `~/.claude/CLAUDE.md`. Section names below (Workflow, Output, the bracket-prefix list) refer to that file.

Run with `--index`, the same hook also injects a generated index of every token at session start, so a mid-sentence token still gets recognized.

The hook reads each top-level entry's backticked tokens, up to its `mean` or `means`, as the patterns to match.

- Read `<N>` as a number and any other `<...>` as free text.
- Add a `<!-- shorthand-match: <regex> -->` line inside an entry for a form its tokens can't spell (a reversed `3c`, a trailing `iter`).

## Whole-message tokens

Interpret a bare one-token reply or a short fixed phrase as shorthand. Fires only when the entire message, or one `;`-separated clause of it, is exactly that token or phrase; if the message or clause starts with a question word (what/how/why/is/should/can/does/...) it's a question *about* the token, not an invocation. A bracket-prefix offer in the previous message outranks this table, per Input in `~/.claude/CLAUDE.md`.

Count a question word as opening a question only when more words follow it: a bare `what` is the token.

- `y`, `ya` mean "yes" (treat as a `y/n?` style answer)
- `n`, `no`, `nope` mean "no"
- `res` means "resend"
- `con`, `cont` mean "continue" (or "resume")
- `r`, `re` mean "retry"
- `refix`, `confix` mean "rebase onto the default branch and fix conflicts"
- `s`, `st`, `sta` mean "give me a status, written for someone with no context":
  - Open with one line naming what we're trying to get done, then one numbered item per entry stacked vertically, each led by a status emoji after its number, per the numbered-findings rule in Output.
  - Cut detail before cutting the orientation; keep the whole thing scannable at a glance.
  - Don't start new work.
  - Close on where the work sits, one label per line.

  The markers, picked by what an item waits on:

  ```
  ✅ done
  🔄 lands on reload or next session
  🛠️ in flight
  ⏳ pending
  ```

  The labels below are the usual ones, not the whole set: omit any that don't apply and add anything else worth mentioning:

  ```
  worktree: <name>
  branch:   <name>
  dirty:    <file count, or "clean">
  ```

  Give each value its own line: stack a label's extra values under the first, aligned, never comma-joined:

  ```
  worktree: fix-login-redirect  (#123)
            add-retry-cap       (#124)
  ```

  A status is a place to act from, so end it on the bracket-prefix menu that applies (worktree menu, loose-end rows, an open pick), rendered in full per the Output rules; with nothing to offer, end on the labels.

- `ses`, `sesid`, `sess`, `sessid`, `sid` mean "print this session's handle as other sessions see it and put it on the clipboard": run `ListAgents` and copy the name and bracket ref from its `This session is` line, wrapped in a label that says what they are (`Peer Claude session dot-star-12 [abcdef] (reach it with SendMessage).`).
  - Label the handle so it explains itself wherever it lands: pasted into another session ahead of a task, a bare `dot-star-12 [abcdef]` reads as a hostname, branch or user, so the receiver misses that the task is about a peer session.
  - Copy the ref along with the name: two sessions can share a name, and the ref is what `SendMessage` uses to tell them apart.
  - Print the full id (as in the scratchpad path) beneath it, labeled, without copying it. A peer can't look that id up, since the session list shows only short refs and the ref isn't a prefix of the id.
- `tell` means "deliver it to that session yourself": send whatever the last message set up for another Claude session (a brief, a handoff, a launch command, a reply to relay) with `SendMessage`, instead of handing it to me to paste.
  - Send to the session the last message named. With none named, run `ListAgents` and pick the live session in the repo the work belongs to; ask whenever more than one is live there.
  - Resolve a terminal name (`ttys003`), session id or id prefix to the session's name before sending, since `ListAgents` lists names alone:
    - Run `~/.claude/hooks/resolve_session_to_name.sh <terminal or id>` and send to the name it prints.
    - Call it unreachable only after that lookup comes up empty.
  - Send the brief's full text, never a summary, with `notify_when_idle: true` so the result comes back here.
  - Never hand over work this session was blocked from; route it back to me instead.
  - With no live session to receive it, say so and fall back to the new-terminal launch command from Workflow in `~/.claude/CLAUDE.md`.
- `2g`, `2nd` mean "summarize this session so far for a second opinion and put the summary on the clipboard": the reader is another model seeing only the pasted text, so write it for someone with none of the session's context. It's a handoff, so don't start new work.
- `md`, `mds` mean "map the instruction docs loaded in this session": render a `flow` diagram from each context channel down to the files it delivered. It's a read, so don't start new work.
  - Group by channel: native memory (global `CLAUDE.md`, the project `CLAUDE.md`, any `CLAUDE.local.md` and its `@` imports, `MEMORY.md`), each `SessionStart` loader call with its `CLAUDE_*.md` files in load order, and fired `claude-mention` pointers.
  - Give each file its absolute path (the real dot-star path where it's a symlink) and its size, plus each loader call's total against the 10,000-character cap.
  - Flag a loader call near the cap, a file offloaded to a preview, or an `@` import or symlink that failed to resolve.
- `todo`, `todos` mean "list the open todos for the repo we're in": run `~/.dot-star/ai/claude/list_open_todos.py` from the repo and send its output whole in a fenced block. It's a read, so don't start new work.
  - Add `--all` when I ask for every todo, the low-priority ones outside every goal included.
  - Read the groups as goals, most important first, then areas holding what no goal covers. Both come from `todo_objectives.md` at the root of the repo holding the todo files. When I switch focus, reorder that file's goals and leave every todo's labels alone.
  - Take a bare-number reply as that row. Numbers are positional and hold only for this render, since banking or closing an entry shifts them.
  - List this repo's banked sessions in their own group below the todos: every entry `banked` reads whose objective needs a change in this repo, named by a `Where` label in any form (its path, a symlink to it, its URL or its bare name). Leave the group out when none match.
    - Leave out an entry whose objective is met in another repo, even when a `Where` label names a file here (one cited for an open question or a note).
    - Render one row per session: a row number, then the title, then its `Last updated` date, oldest first.
    - Continue the row numbers from the todos, so a bare-number reply names one row across both groups.
    - Resume a picked session the way `banked` does.
- `what`, `next` mean "what should I work on next?": suggest three things worth picking up in the repo we're in, my pick first per the recommended-pick rule in Output. It's a read, so don't start new work.
  - Draw them from this session's loose ends first, then the open todos in `todo` order.
  - Say what each one gets me in a few words, plus one line on why the pick leads.
  - Number the rows, so a bare-number reply starts that one.
  - Suggest fewer when fewer are open; never invent work to fill the list.
- `bank`, `bt` mean "bank todo" (or "bank task"): bank the loose ends the conversation just named as todos, per the banking rule in Output and `~/.dot-star/ai/contexts/todo-banking.md`.
- `cbank` means "bank a consideration": bank the point the conversation just raised as a todo whose task is to consider it, not to carry it out, per `bank`. Lead the entry with `Consider` (`Consider moving the cache into the loader`), so whoever picks it up weighs the idea and decides rather than implementing it.
- `sbank`, `bank session`, `bank this session` mean "bank this session": offer two readings of its objective, get my pick, then save an entry to `~/.dot-star/ai/contexts/private-resume-unfinished-sessions.md`, so a new session can pick the work up after this one is gone. It's a handoff, so don't start new work or finish what's open.
  - Write for someone with none of this session's context: lead with the objective and keep the work done so far to a few short bullets.
  - Make the entry stand alone: never point at this conversation, a `/tmp` path, a worktree or an unpushed branch, since each gets deleted.
  - Draft one entry in this shape, dropping any label with nothing to say:

    ```
    ## <Verb-first title>

    - **Objective:** <what we're trying to get done and why>
    - **Done when:** <how to tell it's finished, by outcome rather than by file or setting>
    - **Stands at:**
      - <one short bullet per fact>
    - **Next step:** <the first thing to do on resume>
    - **Decided:**
      - <a choice already made, with its reason>
    - **Open question:**
      - <a decision that's mine to make>
    - **Notes:**
      - <anything else the next session needs that's written down nowhere else>
    - **Where:**
      - <repo, PR or ticket, one per bullet>
    - **Created:** <YYYY-MM-DD>
    - **Last updated:** <YYYY-MM-DD>
    ```

    - Break a label drawn with a nested bullet onto nested bullets even when it holds one fact.
    - Give every item that can change on its own (a file, key, setting or PR) its own bullet, never an inline list.
    - Start both dates on the same day. A re-bank moves `Last updated` and leaves `Created` alone.
    - Describe pending edits under `Stands at`: what they built, what's still wrong and that they'll need redoing.
    - Open `Next step` by asking me what's happened since, when this conversation doesn't say.
    - Keep advice under `Notes` to one bullet: what it concluded, never its steps, checks or cautions.
  - Give a session its own file instead when it holds a plan we worked out together (choices I made or research that's slow to redo): `private-resume-unfinished-session-<thing>.md` beside the shared one, `<thing>` naming the objective in a few words.
    - Count one next step as no plan, so it stays a shared entry.
    - Count advice you could write again from the objective as no plan, however many steps it lists, so it stays a note in the shared entry.
    - Write the same entry without `Decided` or `Next step`, then a `## Design` section and a `## Steps` section.
      - Hold in `## Design` what we're building, each decision with its reason and what got ruled out.
        - Open it on `**Status:** agreed` or `**Status:** draft`, by whether I signed off on the plan. Add nothing after that word.
      - Hold in `## Steps` every step as a checkbox (`- [ ] <Verb-first step>`), grouped by repo when the work spans several.
        - Track progress only there: leave out of `Stands at` anything a box already shows.
        - Read the first unticked box as the next step wherever a rule here names `Next step`.
    - Show the filename, design and steps in the draft, so I can send it to the shared file instead.
    - Create the file beside the shared one's real path (`readlink -f`), then link it into `~/.dot-star/ai/contexts/` under the same name.
  - Run this check on every draft before showing it and on every update before committing it, fixing each miss first:
    1. Every part of `## Design` that takes work has a box in `## Steps`.
    2. Every box matches the repo's current default branch: ticked only when the work landed there.
    3. Every decision is one I made or agreed to. Move anything else to `Open question`.
    4. Every name in the entry (a file, setting or secret) matches the code as it stands.
    5. The entry stands alone, per the rule at the top of this list.
  - Show two readings of what I'm after, numbered `1` and `2`, likeliest first. Give each its own title, objective, done when and next step, then show the remaining labels once beneath both.
    - Make the readings differ in the goal itself (the literal ask against the larger aim behind it), never only in wording.
  - Ask `Bank which one?` with **`[1]`** and **`[2]`** stacked beneath it, each followed by its title, and stop there. Write nothing until I answer.
    - Show the commit subject each pick would use on its own line beneath that pick's title, drafted per `~/.claude/styles/commit-message-style.md`.
      - Word it `Add task to <goal>`, the goal being that pick's title trimmed to its load-bearing words: title `Speed up the nightly export so it ends before work`, subject `Add task to speed up nightly export`.
      - Open on `Update task to` instead when the pick updates an existing entry.
    - On `y` or `1`, append the entry with reading 1.
    - On `2`, append the entry with reading 2.
    - Commit the saved entry right after either pick with that pick's subject verbatim. The pick approves the subject, so skip the `commit` skill.
      - Commit only this session's entry, in the repo its real path sits in. Leave anything else pending there and name it in the reply.
    - On `n`, write nothing and ask what I'm after.
    - On a correction, redraft and ask again.
  - Update the existing entry when this session resumed one or an entry matches its title and objective, never a second copy. Ask me when the match is unclear.
    - Edit only the lines whose facts changed: tick a box, add a line or delete one that's no longer true. Never reword a line that still holds.
    - Move a file still holding a `## Plan` section to `## Design` and `## Steps` first, as its own commit (`Clean up <thing> plan into design and steps`).
  - Read `git status --porcelain` for the pending edits and leave the worktree, branch and edits exactly as they are.
    - Warn me in one line above the question when those edits would be slow to redo, so I can commit them first.
  - Edit the file at its real path (`readlink -f`), touching only this session's entry, since other sessions bank into the same file.
  - Once it's saved, name the file and say that a bare `z` closes the session and keeps its worktree. Never render `z` as a bracket option.
- `banked` means "list the banked sessions": render the entries in `~/.dot-star/ai/contexts/private-resume-unfinished-sessions.md` plus every `private-resume-unfinished-session-*.md` beside it, one numbered row each with the title, repo and `Last updated` date, oldest first. A bare-number reply resumes that entry in this session.
  - On resume, work from the entry alone, never hunting for the old worktree: check whether its PR is still open, restate the objective and next step, then start on the next step.
    - Check a plan against the code as it stands first and tell me where it no longer fits.
  - Keep the entry until its objective is done, then delete it. For a session with its own file, delete the file and `unlink` its link.
- `ae` means "anything else?": list what's still open before we wrap (loose ends, unverified claims, follow-ups the work implies), one numbered item each, ending on the loose-end menu from Output. With nothing open, say so in one line. It's a read, so don't start new work.
- `le` means "loose ends": list only the work this session surfaced but didn't do (a figure still unsourced, a file still to write, a decision that's mine to make), one numbered item each, ending on the loose-end menu from Output. With none, say so in one line. It's a read, so don't start new work.
- `eg`, `egs`, `examples` mean "show me examples"
- `play` means "play it out": simulate how the situation under discussion unfolds from here, turn by turn. Voice the other side's likely moves (a reviewer's pushback, a script's output, a user's next click) and show my best move after each one. Branch wherever a realistic alternative splits the path. It's a rehearsal, so don't send, write or run anything.
- `deep`, `deeper`, `deep <x>` mean "deepen the task, don't widen it": answer as a top practitioner in the task's field would, then rewrite my prompt to ask for that. It's a plan, so don't start the work.
  - Name what that practitioner would do here that the prompt doesn't ask for.
  - Name the rawest material they'd start from instead of what's already been digested for me (the logs over a summary, the source over its docs, the rows over the chart).
  - Name the specific methods and tools they'd use.
  - Name what, other than you or me, would show the result is right (a test, a benchmark, a measurement, a domain reviewer).
  - Render the rewritten prompt in a fenced block that asks for exactly those.
  - End on a menu with a row that runs the rewritten prompt here.
  - Read a trailing `<x>` as the task to deepen (`deep the loader rewrite`); bare, it deepens my last request.
- `sam`, `samp`, `sample`, `val`, `validate` mean "render a worked example of what we just changed, as it would fire in practice, so I can check it does what I meant": pick a realistic input (this session, where it fits), show the output the change produces, then name what's new against the old behavior. `show` renders the edit itself; `sample` renders what the edit produces. It's a preview, so don't start new work.
  - Give each run its own block under a divider when the sample spans several runs, per the "Hand over a program's output" rule in `~/.claude/CLAUDE.md`.
- `te`, `each`, `test each` mean "test each item the previous message listed, one at a time" (the changes, options, edge cases or fixes): run a real check per item rather than one check over the batch, then report one numbered line per item led by a pass/fail emoji, per the checklist rule in Output.
- `opt`, `opts` mean "show me options"
- `show`, `show me` mean "render the thing the previous message described as its actual artifact": the literal file lines, sample output, or rendered text, so I can evaluate it rather than read another description of it. It's a preview request, so don't write the file or run the action until I say so.
- `flow`, `ascii`, `ascii flow` mean "render the thing under discussion (a pipeline, control flow, data flow, architecture) as a text diagram with boxes and arrows, using box-drawing and tree-branch glyphs (`└─` `├─` `│` `→`) where they read cleaner than plain ASCII (`+` `-` `|`)"
- `vflow` means "visual flow": render the thing under discussion (a pipeline, control flow, data flow, architecture) as a Graphviz graph. Write the DOT source to the session dir, render it with `dot -Tpng -Gdpi=144`, name the PNG per the review-round rule and reveal it in Finder. Prefer it over `flow` when the graph has cycles, crossing edges or too many nodes for box-drawing glyphs.
- `tl`, `timeline` mean "render the events under discussion as a timeline table": one row per event, oldest first, each showing the gap from the row above. A channel style doc may specialize the layout.
- `defend`, `prove` mean "defend/prove the prior reply" (justify each claim or item in it)
- `bu`, `bu <x>` mean "be brutally honest": critique `<x>` (anything the message names or carries), or the thing under discussion when bare, with nothing softened.
  - Open on the harshest true verdict, in one line.
  - Number each weakness, worst first; keep a strength only where it moves the verdict.
  - Render the fix for the worst weakness.
  - Never invent a flaw; say so when it holds up.
  - It's a judgment, so don't edit anything; end on a menu offering the fix.
  <!-- shorthand-match: \bbu\b -->
- `w`, `weigh` mean "weigh the options the previous message numbered and pick one":
  - Render the option-comparison grid from the `~/.claude/CLAUDE.md` Output section (one row per criterion, one column per option, each cell led by a signal light), then a `❯` on the pick with the deciding reason.
  - It's a judgment, so don't edit anything.
  - Trailing numbers narrow the field (`w 2 4` weighs only options 2 and 4).
  <!-- shorthand-match: ^w( \d+)+$ -->
- `tcomp`, `tc` mean "do a table compare of the options the previous message numbered":
  - Render the option-comparison grid from the `~/.claude/CLAUDE.md` Output section (one row per criterion, one column per option, each cell led by a signal light) with no pick and no `❯`.
  - The verdict stays mine.
  - It's a read, so don't edit anything.
  - Trailing numbers or bracket letters narrow the field (`tcomp 2 4` compares only options 2 and 4; `tc im` compares only the `[im1]` and `[im2]` rows).
  <!-- shorthand-match: ^(tcomp|tc)( ([a-z]{1,3}\d*|\d+))+$ -->
- `harden`, `bake`, `firm` mean "strengthen the rule i just hit" by tightening it in the doc that holds it: `CLAUDE.md`, a `CLAUDE_*.md` sibling or a personal context doc. Promote it into the matching one if it lives in memory. Memory isn't durable enough to harden into.
- `miss`, `miss <x>` mean "you missed something I then had to fix or correct": look back over the last turn or two for the correction I made (or, in a forked session, over the parent session's last three turns, which the SessionStart hook quotes; open the parent's transcript only when the correction isn't in them), name what was missed and why, then offer to `harden` the rule that should have caught it. A trailing `<x>` is my comment on the miss (`miss you dropped the weekday`); take it as the lead on what was missed. Never ask what `miss` means.
- `cod`, `codify` mean "codify the rule" (invoke the `codify` skill): promote a saved memory into a mechanism that fires on its own (a hook, `settings.json` entry, `CLAUDE_*.md` line, shell alias, or skill).
- `dur` means "durable fix": fix the cause, not the symptom.
- `wl`, `wl <x>`, `whitelist`, `whitelist <x>` mean "whitelist the acronyms `check_acronyms.py` just flagged": add each to its `WHITELIST`, then run `check_acronyms_test.sh`. A trailing `<x>` names which ones (`wl FOO BAR`). Always run it in a forked background agent, as if paired with `bg`, even when the prompt carries no `bg`.
  - Remove a mixed-case one (`IaC`) from `MIXED_CASE_FLAG` instead.
  - Skip the correction table.
- `pwl`, `pwl <x>` mean "personally whitelist the acronyms `check_acronyms.py` just flagged": `wl` aimed at the gitignored `check_acronyms_whitelist.local.txt` beside the hook instead of the committed `WHITELIST`, one acronym per line.
  - Reach for it when an acronym only matters on one machine.
  - Write it in the folder `readlink -f ~/.claude/hooks` names, never in a worktree's copy.
  - Run it in a forked background agent too.
- `t`, `trim` mean "strip whatever we're working on (a comment, a sentence, a rule, a block of code) to its load-bearing parts": cut non-load-bearing content outright (niceties, rationale, cross-references already obvious from context), not just tighten the wording, while preserving every constraint; flag anything load-bearing that can't be cut rather than dropping it silently.
- `ws` means "add whitespace for readability": reformat whatever we're working on (a doc, code, a comment, a rule) with blank lines between stanzas and sub-bullets for dense lists so it scans better, without changing the content.
- `vws` means `ws` weighted vertical: reach for blank lines first and add sub-bullets only where spacing alone leaves the block dense. Match the surrounding list's density, though: where the neighboring bullets sit tight, the block stays tight too, sub-bullets included.
- `gen`, `gen <x>`, `generalize`, `generalize <x>` mean "make it less narrow": widen whatever we're working on past the one specific case it's tied to, keeping its shape. A trailing `<x>` names which part to widen (`gen rendered example`, `gen <function>`).
  - Swap an example's real pasted content (a commit message, path, value) for a neutral placeholder showing the same pattern, as `neu` does.
  - Pull a value hardcoded into code (a repo path, a name) out into a parameter the caller passes, and rename anything whose name still carries the one case.
- `neu`, `neu <x>`, `neutral` mean "neutralize the examples": when an example carries my real pasted content (a commit message, path, value), swap it for a neutral placeholder showing the same pattern. A trailing `<x>` names which example to neutralize (`neu rendered example`).
- `uns`, `uns <x>`, `unstale`, `unstale <x>` mean "unstale the prose": bring the prose we're working on (a doc, comment, commit subject, PR body, drafted message) back in line with the work it describes, rewriting only the claims that no longer hold (a renamed thing, a count, a moved step, a stale reason) and leaving the rest as it stands. A trailing `<x>` names which prose (`uns PR body`).
- `rf`, `rf <x>`, `reframe`, `reframe <x>` mean "same point, new angle": keep what the thing under discussion (a wording, name, title, idea) has to get across and tell it from different angles. A trailing `<x>` names which part to reframe (`rf the title`).
  - Open on the point being kept and the angle it's told from now.
  - Number the options and lead each with its angle's name (outcome, reader, contrast, playful), then the rendered wording beneath it.
  - Give every option its own angle: a synonym, a new emoji or a reordering at the same angle counts as the same option.
  - Drop any part of the current version that only served the old angle (a metaphor, a matching emoji).
  - It's a preview, so don't edit anything until I pick.
- `u` means "you run it" / "you do it" (carry out the just-suggested command, script, or action yourself instead of expecting the user to)
- `c`, `cm`, `commit` mean "commit" (invoke the `commit` skill).
- `c<N>` (e.g. `c2`) means "commit with subject draft N": the worktree menu lists its drafted subjects under the commit row as `[c1]`, `[c2]`, `[c3]` (see the worktree menu rule in Output), and the number names one.
  - The pick is already made, so the commit runs with that subject verbatim and skips the skill's draft-and-pick step.
  - Accept the number first too: `3c` picks the same draft as `c3`. The reversal holds for every draft token (`3f`, `3p`, `3L`, `3x`), since the letter and number together name one row whichever leads.
  - One `c<N>` picks one commit: the number names a draft under exactly one commit's tree, so with two or more commits pending (one per repo, say) the reply names one per commit (`c2 c5`). A reply that covers only some of them commits those alone; the rest stay unpicked and get their trees re-offered.
  - `p<N>` and `L<N>` pick the same draft N from the commit row's list (the promote and land rows carry only a `[pN] ...` stand-in), then promote or land.
  - `f<N>` picks from the fold row's own list instead, since a fold's subjects describe the combined diff rather than the pending change alone, then folds into the target commit with that subject. A bare `f` folds under the target's existing subject.
  - `c<N> iter` is the `<N> iter` form: refine draft N, no commit yet.
  <!-- shorthand-match: ^((c|f|p|l|x)\d+|\d+(c|f|p|l|x))( ((c|f|p|l|x)\d+|\d+(c|f|p|l|x)))*( iter)?$ -->
- `cs` means "commit only the already-staged changes": like `c` (the `commit` skill), but never auto-stage; if nothing is staged, stop.
- `cu`, `uc` mean "you pick": with subject drafts on screen (the `commit` skill's numbered list or a menu's `[cN]` tree), pick the draft that best fits the diff, commit with it and say which one and why. Same as the menu's `[cu]` row.
- `cu<N>`, `uc<N>` (e.g. `cu1`) mean "you pick for commit N only": in a series menu, pick the best fit from commit N's own drafts, commit it, say which one and why, then re-offer the commits still pending. Same as the menu's `[cu1]` row.
- `sc` means "separate commit(s)": split the pending changes into one commit per logical change, staging each by path and running the `commit` skill once per commit.
- `ca` means "commit pending edits per my style": apply the Principles' commit rules (one intent per commit, a refactor split ahead of its change, a `.meta.md` skeleton first), so one intent lands as one commit and several as a series, each staged by path and run through the `commit` skill.
- `🚢` means "ship it" (land the work)
- `z` means "close this session, keeping its worktree and transcript": `exit_session_when_close_reply_submitted.sh` closes it before you see it, unless your last message offered a `[z]` option. Sent mid-turn it reaches you with a close mark already written; finish the turn and the session closes when it ends.
- `split`, `sp`, `prs` mean "propose splitting the current change into separate PRs": offer the unsplit PR first, then a split into 2, into 3 and so on while each PR still carries one intent, with line counts beside every PR. It's a plan, so don't branch, commit or push.
  - Count from `git diff --numstat <merge-base>`, summing each file's adds and deletes into the PR that would carry it.
  - Write each option as a numbered choice: a one-line summary of the cut, then one indented line per PR with its subject, base, file count, `+adds` and `-deletes`.
  - Name each PR's base so standalone and stacked PRs read apart at a glance: `standalone` for a PR that merges on its own, `on 1` for one stacked on the option's first PR. A standalone PR reviews and merges independently, where a stack stalls every PR above the one held up in review.
  - Render the options in a fenced block and right-align the file count, `+adds` and `-deletes` into columns shared by every option, so the counts compare top to bottom.
  - Carry each option's totals on its summary line, summed over its PRs and aligned in the same columns.
  - Mark my pick with `❯` and say why in one line.
  - Prefer standalone: pick a cut whose PRs are all `standalone` whenever one keeps each PR to one intent. When only a stack does, name the dependency that forces it.
- `ppr` means "show me the prospective PR": render the title and body exactly as `gh pr create` would receive them, so I can edit them before the PR exists. It's a preview, so don't push or create the PR until I approve the text.
  - Label every field in bold, each on its own line: `**Head:**` and `**Base:**` with the branches, then `**Title:**` and `**Body:**`.
  - Put the title under its label and the body in a fenced `markdown` block under its label, so the body shows as source I can copy and edit. Keep the fence on every re-render.
  - Create the PR from the approved text verbatim (`--title`, `--body-file`), never a fresh draft.
- `pt`, `ptic`, `ptix` mean "show me the prospective ticket": render it exactly as the tracker will receive it, so I can edit it before filing. It's a preview: don't file until I approve the text.
  - Label every field in bold, each on its own line: `**Tracker:**`, `**Destination:**` (repo or project) and every other field the ticket sets (`**Issue type:**`, `**Labels:**`), then `**Title:**` and `**Body:**`.
  - Put the title under its label and the body in a fenced block in the tracker's markup under its label, so the body shows as source I can copy and edit. Keep the fence on every re-render.
  - File from the approved text verbatim, never a fresh draft.
- `<N> iter` means "option N is the front-runner, but iterate on it": treat N as the starting point and propose refinements rather than committing it as-is. E.g. `2 iter` → improve on option 2.
- `<x> vs <y>` or `<x> v <y>`, as a whole message, means `w <x> vs <y>`. Treat a `vs` or `v` inside an ordinary question or sentence as prose; it fires only when the candidates and their separator make up the entire message.
- `dbg`, `dbg site` mean "I armed a tab with Debug Bridge, so connect to it": start `~/Projects/util/extensions/debug_bridge/start_server.sh` in the background, then run `eval.sh` beside it on `document.title` and report the armed tab's title and the URL its result carries. Never ask which site; the result names it. Stop the server once I'm done debugging. Bundle each question into one `eval.sh` call: pipe a multi-line script on stdin that returns one object holding every value the question needs, with each probe in its own `try`/`catch` so one failure reports beside the rest.
  <!-- shorthand-match: \bstart(ed|ing)? (a )?(site )?debugging\b -->
- `mem` means "check what is using memory right now": run `~/.dot-star/ai/claude/report_memory_usage.sh` at once and show its output whole, then name the app driving Memory Used and the fix that would shrink it (close idle sessions, clear a terminal's scrollback, restart the app).
- `exp <x>` means "explain `<x>`" without acting on it; re-offer any menu it came from.
- `h <x>` means "how do I `<x>`?": answer with the steps to do `<x>` without doing it yourself. The question is the request, so `u` is how to hand the doing over.
- `nvm <x>`, `ab <x>`, `abandon <x>` mean "stop pursuing the `<x>` objective": drop the work toward it and its pending menu rows, then carry on with the objectives left. Any prefix of `abandon` from `ab` up counts.
  <!-- shorthand-match: ^(nvm|ab(a(n(d(on?)?)?)?)?) .+$ -->
- `o <x>` means "omit `<x>`": cut `<x>` from whatever we're working on and leave the rest as it stands.
- `r <x>` means "replace `<x>`": swap `<x>` for an alternate word or phrasing in whatever we're working on and leave the rest as it stands.
- `show me <x>` means "render `<x>` concretely": `<x>` names something the last message described (a rule, an edit, an output line, an option); produce that artifact itself, not a summary of it. Same preview-only semantics as `show`.
- `w <x> vs <y>` or `w <x> v <y>` means "weigh `<x>` against `<y>`": the `w` judgment over candidates named in the message instead of numbered ones. Take any number of them (`w <x> vs <y> vs <z>`).

## In-message tokens

Interpret these tokens as shorthand for the named referent when they appear inside a user message (not as a whole reply). These are **input-only**: expand them when reading user input and always write the full word ("clipboard", "options", "root", "spreadsheet", "worktree") in own output. Never echo the shorthand back in status updates, prose, or commit messages.

- `bake-off`, `bakeoff` mean "build a bake-off for the options under discussion": a lineup script and an elimination-round script, per the visual-choice rule in Output, each handed over as `wf <script>`.
- `bg` means "run the action beside it in a forked background agent" (`p bg`, `bg s`): read the paired token as it would read alone; `;` separates several (`p bg; bg s` forks two). Read `bg` as prose when no action sits beside it.
- `c`, `cb` mean "clipboard" (e.g. "... to c", "... to cb"; a whole-reply `c` means commit)
- `elimination round` means "build only the elimination-round script for the options under discussion": one option at a time in its real context, yes or no, rounds over the kept options until one is left, handed over as `wf <script>`.
- `nw`, `nwt` mean "no worktree": waives the isolated-worktree default (see Workflow).
- `opts` means "options": a request for numbered choices, answered per the numbered-choice rules in Output (e.g. "give me opts for the exit flow", "opts on naming"). Bare `opt` stays unmapped mid-message, since "opt in" and "opt out" are real phrases.
- `pmd` means "the personal context docs" (the gitignored `~/.dot-star/ai/contexts/private-*.md` files)
- `r` means "root" (the main checkout, vs. a worktree; a whole-reply `r` means retry)
- `sta` means "give me a status": apply the `s`/`st`/`sta` entry under Whole-message tokens, even though other words surround it.
- `trix` means "spreadsheet"
- `wt` means "worktree"
