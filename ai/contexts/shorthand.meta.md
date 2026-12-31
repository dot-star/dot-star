#



Generated from this file, so the index can't drift from it; one parse per session costs far less than loading the whole doc.



-
-

##



A lone word can't be asking about a token, since it names none.

-
-
-
-
-
-
-
  -
  -
  -
  -

  A status reader acts on ⏳ items, so an apply step dressed as pending reads as work owed; nothing is owed, only a restart.

  ```



  ⏳ matches the loose-end emoji in the category list, so a pending item reads the same in a status as anywhere else; 📋 means bank.
  ```



  ```



  ```

  A comma-joined row wraps in the terminal, so the reader hunts for where each value starts instead of scanning down one column. The labels fence above shows only the single-value form, which left several worktrees to improvisation and produced a one-line comma list. The example uses placeholder names and pull request numbers to show shape without real branches.

  ```


  ```



-
  -
  -
  -
- Copy-pasting a brief from one session into another is the cost the token removes.
  - A message sent to the wrong session lands in that session's work with nothing reporting the miss, so a pick is safe only when one candidate is live.
  - Session ids are the handle the user sees everywhere else (statusline, scratchpad dir, transcript file), so an id is the natural way to name a target.
    - The sessions registry is the one place that pairs both. The script reads it the same way every time and fails loudly on a prefix two live sessions share, or on a session that has exited, rather than guessing.
    - A send to the raw id fails and reads as "not listed" when the session is live under a derived name, so the lookup comes before any report of unreachability.
  - The receiver sees none of this session's context, so a summary drops what it needs. The idle notice closes the loop, so the sender learns the outcome without polling.
  - A peer running blocked work bypasses the user's permission decision. The harness already forbids it, but one-word delegation makes the slip easy, so the rule sits where the shortcut lives.
  - Workflow already names the launch command as the fallback, so the token reuses that path rather than inventing a second one.
-
-
  -
  -
  -
- One script finds, sorts and numbers the entries, so every list comes out the same and no session re-derives the order by hand.
  - The default list hides those behind a count: they're the bulk of a long backlog and none is due soon.
  - A priority only compares todos within one project, so a list spanning projects needs the goals to say which comes first. An area gives every other todo a home, so nothing drops out of sight. Moving one line there switches focus without relabeling anything.
  -
  - A banked session is unfinished work on the repo too, so a list of what's open that skips it reads as complete when it isn't. Other repos' sessions stay out, since `banked` already lists them all.
    - The group reads as this repo's work, so a session that only cites a file here looks misfiled. `Where` holds every place a session touches, so a label alone can't tell the repo being changed from one being mentioned.
    - Sessions carry no priority or severity, so the todo sort has nothing to place them by.
    -
    -
- `todo` lists everything and leaves the choosing to the reader, where this one does the choosing. Everyday words need no memorizing.
  - Loose ends lead because their context is still loaded, so they cost least to finish now.
  -
  -
  - A padded list hides how little is open.
-
-
- Closing a stalled session used to cost its objective: `cleanupPeriodDays` deletes the transcript within days, so a resumable session is only resumable for a short while. The entry is the durable copy.
  - The objective is what gets lost and can't be rebuilt; the work itself sits in git.
  - A pointer to a transcript, a session temp file or a swept worktree leads nowhere by the time anyone resumes.
  -

    ```

















    ```

    - A new fact then diffs as one added line.
    - Swapping one item then touches one short line instead of the whole sentence around it.
    - Entries can outlive the year, so the dates carry it.
    - A file list means nothing once the worktree is gone; what the edits taught still saves the next session from the same problem.
    - A step written as if nothing happened sends the next session over ground already covered.
    - Steps can be written again from the objective, so they only bury the finding.
  - A plan sits in no commit, so it goes for good with the transcript. In the shared file it would bury the short entries around it.
    -
    - Generic steps saved as a plan get followed in order on resume, when the first move should be asking what has changed since.
    - The two change at different speeds: a design moves only when a decision does, where steps move every session. Mixed in one section, finished work gets recorded by rewording the plan.
      - A plan cut down to its steps gets its rejected paths retried. A `Decided` label beside the design would hold the same decisions twice.
        - An unlabeled draft reads as a decision and gets followed as one. A note after the word goes stale and needs rewording at the next re-bank.
      - Finishing a step then diffs as one ticked box.
        - A fact kept in two places costs two edits each time it changes and lets the copies drift apart.
        - A separate `Next step` line would need rewriting each time a box gets ticked.
    -
    - The session-start check flags a personal doc that has no link.
  - Each rule here is easy to follow alone and easy to miss while writing; only a list gets run against the finished draft. An update skips the draft, so it needs its own pass.
    1. Progress is tracked only in the boxes, so design work without one gets missed on resume.
    2. A box ticked from memory hides work that never landed, and an open one gets landed work redone.
    3. A suggestion filed as a decision gets followed without ever being weighed.
    4. A later change can rename what the design describes, and the resumed session builds to the old name.
    5. What feels obvious mid-session is exactly what the next session can't see.
  - The session guesses its own objective, and a wrong guess is easier to spot beside a second one than alone.
    - Two wordings of one goal leave nothing to pick between.
  - A wrong objective gets corrected only while the conversation that corrects it still exists.
    - A pick approves only what was on screen, so the subject has to be there before the answer.
      - "Bank" is shorthand a log reader doesn't know. The title keeps its full detail because the entry has to stand alone.
      -
    -
    -
    - An entry left uncommitted trips the session-start check in every later session. A second question costs a turn for a choice already made.
      - Several sessions bank into the same file, so committing the whole file could sweep in another session's entry under the wrong subject.
    -
    -
  - Two entries for one objective drift apart and both read as open.
    - Redrafting the whole entry on each re-bank buries the news under rewording.
    - The one big reshaping diff stays apart from the update, so the update shows only its news.
  - Banking is a pause, so it never decides what happens to pending work.
    - The entry keeps a description of the edits, never the edits themselves.
  -
  - `z` keeps the worktree where `x` lands it. A bracketed `z` reaches the model instead of the hook that closes the session, costing an extra turn.
-
  - The worktree has likely been swept by then and the PR may have merged while the entry sat.
    - The code moves on while a plan sits.
  - An entry deleted at resume is lost if that session stalls too.
- Asking whether anything is left is a common close-out question, so two letters save typing it; the menu at the end lets the answer turn straight into action.
- Narrower than the wrap-up question above it: that one also sweeps in unverified claims and implied follow-ups, where this one asks only for the undone work, so it fits mid-session too.
-
-
- A request names the deliverable a non-expert would name; asking how an expert would work surfaces the depth it left out without widening its scope. Stopping at the rewrite keeps the deeper version a proposal.
  - The gap between the request and expert practice is the point of the token.
  - A digested input already carries someone's choices about what mattered; the raw material lets those choices be checked rather than inherited.
  - Concrete methods turn "be thorough" into steps that can be run.
  - Agreement between writer and reader proves little; an outside check makes "right" falsifiable.
  - The fence keeps the rewritten prompt copyable as source for a new session.
  - Without a run row, accepting the deeper version costs typing a sentence.
  - Bare use deepens what was just asked; `<x>` deepens a task named in passing.
-
  - A sample often runs several scenarios, which is where runs get blurred together. This line points at the rule rather than restating it, so the hook shows the rule when `samp` fires without the two copies drifting apart.
- A single check over the whole batch hides which item failed, so each item gets its own check and its own result line.
-
-
-
- Graphviz places the nodes and routes the edges itself, so a graph with cycles or crossings stays readable where hand-placed glyphs tangle. `-Gdpi=144` is the Retina density the Workflow screenshot rule asks for; `dot` defaults to 72, which renders blurry.
-
-
- The opposite pole of `defend`: that one argues for a thing, this one argues against it. Default replies soften critique into balanced pros and cons, so asking for honesty in a full sentence each time is the cost the token removes. The target isn't always the prior reply: it can be anything the message itself names or carries.
  - A reader skimming for the problem stops at the first line, so the verdict leads.
  - Strengths listed for balance bury the weaknesses the token asked for; one survives only when it moves the verdict.
  - A rendered fix turns the critique into a decision instead of a mood. A score would add false precision on top of the ranked list, which already carries the weight.
  - Brutal honesty asked for invites performed toughness; a made-up flaw is as dishonest as a hidden one.
  - The ask is for a read, not a rewrite, but the menu keeps the fix one token away.

-
  - The grid is defined once in `CLAUDE.md`, so a grid built without the token takes the same shape; the parenthetical stays because this entry gets injected alone.
  -
  -

- `w` ends on a verdict, which anchors the reader before they've formed their own; `tcomp` hands over the same grid for comparing without that nudge. `tc` is the short form: without it, a `tc` prompt matched no entry, so the reply guessed `tcomp` from memory and ended on a pick anyway.
  -
  -
  -
  - Bracket letters count because the options being compared are often a menu's `[im1]`/`[im2]` rows rather than a numbered list; the letters prefix-match, so `im` narrows to every `[im<N>]` row.

- A channel rule (texting, hosting, recruiting) lives in a personal context doc that loads on mention rather than through a `CLAUDE_*.md` sibling, so naming only the always-loaded files sent its hardening to the wrong place; targeting whichever doc holds the rule also makes a separate personal-doc token unnecessary.
- A correction I had to make myself is the signal; the token points back at it so the miss gets diagnosed and its rule tightened instead of answered with a clarifying question. A comment after the token points the review straight at the miss, so it needn't dig the correction out of recent turns, and the fork hook hands both over together. The quoted turns spare a fork the slow dig through a transcript that runs to a megabyte; the correction sits in the last turn or two, so three turns cover it with one to spare.
-
- One token answers a patch-or-cause question after a proposed fix. "Fix the cause" ties it to "Fix at the source" in the always-loaded `CLAUDE.md`, which "durable" alone might lose to "Prefer robust over brittle".
- A whitelist edit plus its test run is mechanical and never needs a decision mid-way, so it shouldn't block the conversation it interrupted.
  -
  -
- A committed entry ships to every machine and to the public repo, so a name that only makes sense on one machine belongs in a file that never leaves that machine.
  -
  - The hook reads the file beside its own resolved path. A gitignored file never rides a commit, so a copy written in a worktree never reaches the live checkout and dies with the teardown.
  -
-
-
-
- A hardcoded value in code and real content in an example are the same narrowness: each ties the work to one case, so one token widens either.
  -
  -
-
- Prose drifts quietly: the work under it changes and the text keeps reading as true, so the refresh has to be asked for. Touching only the stale claims keeps the diff to what changed.
- Asking for more options tends to return the same angle with the surface swapped, so the list grows without the idea moving; naming the angle is what forces a real change.
  - The kept point is the test each option gets held to; without it a reframe drifts into a different message.
  - Picking an angle is a quick call; polishing the wording comes after, through `<N> iter`.
  -
  - A leftover from the old angle quietly pins every new option to it.
  -
-
-
-
  -
  -
  -
  -
  -
  -

-
- Lifts the menu's `[cu]` row into the table so a bare `cu` after the `commit` skill's plain pick list matches too; without it the hook injects nothing and the meaning gets guessed. Differs from the `cu` shell alias (`commit_clean_up`) on purpose: at a pick list the drafts are on screen, and a `Clean up` subject would mislabel a real change.
- Reads the number as the commit's position in the series, unlike `c<N>`, where it names a draft; without an entry of its own, `cu1` invites the draft reading.
- Sits beside `cs` because the two letters swap: `cs` commits what's staged as one commit, `sc` splits the pending work into atomic commits per the one-intent-per-commit principle.
- Generalizes `sc`: where `sc` presumes the edits split, `ca` lets the commit rules decide, so a single-intent change still lands as one commit.
-
- Skips the prune mark, which is all that sets it apart from `xx`: the session stays resumable. Closing from the hook also avoids the keep-or-remove worktree dialog `/exit` shows, which no setting can turn off. An offered `[z]` option wins, since closing there throws away the pick and the session with it.
-
  -
  -
  -
  -
  -
  -
  -
- A first-draft PR title and body rarely land without edits, and an edit after creation means retyping in the browser while reviewers may already be notified; previewing first moves the edit to where it's free.
  - The branches show where the PR goes, catching a wrong base before any text gets polished. A bold label per field is what makes each one findable: placed but unlabeled, the branches blend into a prose sentence and the title reads as one more line of prose.
  - A fenced body keeps its markdown as source: rendered, the headings and bullets lose the characters that need editing. A complaint that the preview is hard to read is a call for labels, never for dropping the fence, which trades one defect for another.
  - Re-drafting at creation time would discard the edits the preview existed to collect.
- The `ppr` preview applied to tickets: a filed ticket notifies watchers and lands in triage before an edit can catch up, so the text gets settled first. Worded tracker-neutral so one entry covers GitHub issues and Jira alike.
  - The destination catches a ticket headed for the wrong repo or project before any text gets polished, the same job the branch line does for `ppr`. The other fields ride along because a tracker like Jira requires some (issue type) that a title-and-body preview would silently pick for me. The bold labels do the same job as in `ppr`: each field stays findable instead of blending into prose.
  - The tracker's markup, not markdown by default: Jira's description syntax differs, so a markdown preview could show text the filed ticket won't. The fence stays on a re-render for the same reason as in `ppr`.
  - Re-drafting at filing time would discard the edits the preview existed to collect.
-
-
- The armed tab is the only thing the bridge can reach, so its own `location.href` answers which site faster and more reliably than asking. The server runs only while debugging so nothing listens on the port between sessions; a leftover background task also keeps the Claude daemon running. The marker catches the spelled-out phrasing (started site debugging) that the token alone misses. A bridge round trip runs in under 100ms, but each tool call costs a model turn of 1.7s or more, so the number of calls, not the bridge, sets how long a debugging question takes. Catching per probe keeps one bad selector from throwing away the values the other probes found.

- I send it the moment the machine feels slow, so running it first and talking second is the point: a snapshot taken a minute later misses the spike. The script reads `footprint`, which counts compressed memory, since `ps` resident size undercounts every app macOS has compressed. The peak column shows how big an app has grown since it launched, which catches a terminal whose scrollback ballooned earlier.
-
-
- `o <x>` cuts text from the thing being worked on; this token drops a whole objective, the work toward it included.

-
-
-
-

##



- Comparing the range and making the final call are different jobs, so the word asks for both scripts at once.
-
-
- Late in a decision the lineup has done its job, so the word skips straight to judging what is left.
-
-
-
-
-
-
-
