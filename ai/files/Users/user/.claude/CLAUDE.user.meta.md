# User preferences

## Principles

-
-
  -
    -
      -
      -
      - Moving the last line of a chain hands its `;` to the neighbor, so a one-line move diffs as two rewritten lines.
      - Moving tokens into an entry of their own is the prose form of extracting a helper; with only code examples above it, a doc edit reads as exempt and lands as one rewritten entry.
      - A one-line bullet listing its items inline (`X or Y`) is neither dense nor two entries, so the triggers above let it through: adding a third item rewrote the whole bullet. The items also shared one claim that turned false for the newcomer, which only surfaced on review. One item per line makes the addition one added line and lets each item carry its own details.
    - A diff-size trigger alone misses the outgrown name: renaming a function the feature now routes a new case through shrinks nothing, so it passes as polish and lands after the feature, which then ships under a name that already lies.
    -
    - When the change supplies the reason for a restructure, the restructure feels like part of the change and skips the split; the test is what the restructure does on its own, never why it's there.
    -
    - A pure move out of a personal repo publishes the known-broken version first, then a fix for a bug that was never this repo's own; the split only pays off when the reader can check the no-op against the original, which needs the original in the same history.
-
-
-
-
-
  - The coupling is the defect whatever form it takes: two copies of one number and a check that relies on another check both break when someone edits the far line without knowing the near one depended on it.
    - A list of members drifts the same way a copied number does: a file added on disk stays out of the list, and nothing fails to say so. A neighbor that lists its own members by name makes the next entry look right in the same shape, so the pair shows both shapes side by side.
      -
      -
    - "The filter already limits it" is true until the filter widens, and whoever widens it is looking at the filter, not at the output three lines down. A redundant escape costs nothing; a missing one costs an injection.
  -
  -
- Naming the source carries the rule past bugs: a warning silenced in config or output corrected by hand is the same patch in another form; the problem returns on the next run.
  - A baseline or ignore entry reads as a fix because the check goes green, yet the code it flags is unchanged. Entries keyed on a line's text also break on the next edit to that line and hide any new finding along the same path. A config setting is the easiest route to miss, since it reads as tuning the checker rather than silencing it, yet it changes what gets reported across the whole codebase to clear one line.
  - Dismissing a warning as a false positive is the step that opens every silencing route, so it carries the burden of proof. "Only used for debugging" holds for one caller; a library function has callers the author never sees. Proof settles whether the code is wrong, never whether the code can be written so the checker follows it, so it doesn't end the search. Variants that only reword the flagged expression fail together for the same reason, which makes a short list of failures look like an exhausted search; a different structure is what tests the idea. Listing the runs shows how far the search went.
  -
  - A special-case rule is the same patch applied to instructions: the rule that let the miss through keeps its wording, so the two now disagree and a reader who trusts the original still misses the case. Fixing the original wording covers the case and every case like it.
  -
  - The price clause binds before any patch exists: weighing an output change as a cost of the real fix and dropping that fix steers the choice toward the patch just as surely as keeping one.
  -
  -
  -
- A sentence only works when the model remembers it; a check fires every time, so a rule both carry is enforced by the check and costs context through the sentence.
  - Prose a check fully covers is pure load-time cost, and it drifts from the check the first time one changes without the other.
  - A narrow hook is a floor, not the rule: deleting the broader prose would shrink the rule to what the hook happens to match.
  - Tone and judgment calls have no mechanical test, so they can only live as prose.
-
  -
-
  -
  -
- An expected outcome costs the reader a read and tells them nothing they didn't already assume; the work still runs, only the report of it is dropped.
  - A passing check is the commonest case of an expected outcome reported anyway.
-
-
-
- A hand-built render looks finished, so its gaps show only when the reader holds it against the real output. A preview of a `foo` report that ships only the changed `bar` section drops every other section, can list entries in an order the code wouldn't and fills a `[name]` slot with a guess where the code would put the real value. Running the code is usually one script and gets all of it right the first time.
  - The changed part is what the reader came to check, so pointing at it saves them a hunt; but they check it in place, and cut out of its surroundings it can't be judged.
  - A mock is sometimes the only option, and a labeled one is honest; an unlabeled one passes as the real output.
  - Runs squeezed into list items blur where one ends and the next begins, and an excerpt per item invites trimming each run to its interesting lines. A divider per run marks the boundary and puts the exit code in the output itself, where the reader checks it, rather than in prose beside it.
-
  - A no-alternative claim reads as settled, so the reader stops looking too. Thinking of two routes was enough to break "the only way to preview a backend change is to deploy": a local server routing to the checkout's own fetch script showed it within minutes.
    - The conditional form reads as a tradeoff rather than a can't, so it slips past the check: once the obvious route breaks a self-imposed limit, the limit gets reported as the answer and no second route is sought, though one that honors the limit is usually minutes away.
    - A shell wrapper can turn a working tool into a `command not found`: `"$(which <tool>)"` under zsh expands to the alias description (`<tool>: aliased to <wrapper>`), so the error carried the alias text while a truncated read of it reported the tool as missing and closed off the one route that would have answered the question.
  -
  - An empty `grep --recursive` over `ai/contexts/` once reported a term appeared nowhere, so the reply said the docs needed no change, while the symlinked personal docs used it in a dozen places. That miss is silent: its output looks like a true absence, so only a scope check catches it. An errored search is the louder cousin of the same miss: a search once died on a shell glob error and the reply still called the file unfindable, though it sat in the repo. The error scrolls past as "no result", so the rule covers both the empty result and the failed run.
  - A follow-up offer once said an edit to a personal context doc needed no commit because dot-star gitignores the path, while the file was a symlink into the personal repo, where the edit sat uncommitted. "Gitignored here" answers for one repo only; the target's own repo still owes the commit, and nothing flags the miss until the edit goes stale.
-
-
-
  -
  -

## Supplemental preferences

-
  -

## Workflow

- A handoff costs the user a context switch: they copy, paste, open a terminal, then relay the result back. This session loses sight of the outcome too. Rules that describe how to hand off read as permission to, so without a stated default sessions reach for the handoff the moment one is described, even when a direct route was open.
- The parenthetical scopes "temporary" to what can be rebuilt. Unscoped, a clone carrying unpushed branches counted as a temporary file and went to `/tmp`, where the nightly cleaner deleted its git data.
- A flat dir of plainly named files mixes every round, so the user has to work out which files are new. The round prefix sorts each set together and marks the newest. A flat prefix beats a folder per round, since the rounds stay side by side for comparison. Two digits keep `ls` sorting past round 9.
  - Finder's Quick Look arrows through files in name order, so a name that sorts out of viewing order makes the user hop back and forth. Splitting a pair across two `n` values (defaults in one, changed in the next) puts the other subject's files between the two halves.
    - With the variant last, the shared subject prefix keeps the pair adjacent, so each arrow press flips between two states of one view.
    - A bare `_after` sorts ahead of `_before` alphabetically; the digit pins the order the eye wants.
  - An after file alone leaves the reader to remember the old state or dig it out of an earlier round. Two full-size files at the same scroll position make even a small shift jump out on each arrow press.
    - The previous round's after is usually this round's before, so the capture already exists. A copy is instant and shows exactly what was reviewed, where a fresh render needs the old code back and can differ in ways the change didn't cause.
    - A composite shrinks each half to fit the screen and makes the eye travel between them, so it hides the small shifts flipping shows.
-
  -
  -
  -
-
  -
  -
  -
  -
  - Repos ignore `.claude/worktrees/` because `EnterWorktree` writes there; a hand-picked path lands where no ignore rule covers it (a session in one repo once made `worktrees/<name>` in another), so every later status check lists it.
    - Most cross-repo edits are a line or two in a context doc, which this session can write directly at the absolute path; routing every one to another session turned a one-line fix into a terminal round trip. The other repo's `CLAUDE.md` never loaded here, so reading it is what keeps the edit inside that repo's conventions.
    - macOS's periodic `/tmp` cleanup deletes by last access, and a clone's object files sit untouched for days while work goes on in the tree, so the git data vanishes first and takes every unpushed commit with it. A checkout under `~/Projects/` is never swept.
      - The edit-in-place and carve-out rules both assume the checkout is already known. Without a lookup step a session cloned fresh into `/tmp` while a checkout of the same repo sat under `~/Projects/` under a different folder name; matching by remote finds it whatever the folder is called.
      - `github_repositories/` already holds the clones of outside repos, so a fresh clone joins them instead of opening a second home.
      - A worktree in the durable checkout gets the same `.claude/worktrees/` placement and cleanup the carve-out sets, so the clone stays on its default branch for the next task.
    - `EnterWorktree` creates only in the launch repo (or one nested inside it) and enters only those repos' worktrees. With the ban unscoped, a handoff was the only legal route to a worktree in another repo, so every multi-commit cross-repo fix became a terminal round trip the session could have skipped.
      - The ban exists to keep worktrees under the ignored `.claude/worktrees/`; the carve-out keeps that path, so the other repo's status stays clean and `wts` still finds it. The `worktree-` branch prefix matches the branches `EnterWorktree` names.
      - The other repo's `CLAUDE.md` never loaded here, so reading it is what keeps the edit inside that repo's conventions.
      - Nothing else cleans up a worktree this session made by hand: `ExitWorktree` only knows the ones `EnterWorktree` made.
    - A handoff costs a paste, a new terminal and a relay back, so it waits for the user to want a separate session. One paste opens that session already briefed, so the user never retypes or relays the context; a bare "start a session there" leaves them writing the brief. Reading the brief from a file sidesteps zsh quoting: the task text often holds quotes, backticks or `!`, any of which breaks an inline single-quoted prompt.
  -
  - Hammerspoon loads its modules from `~/.dot-star/tools/hammerspoon/` (`script/post_install.sh:331`), the main checkout, so a worktree edit can't run until it lands; every tweak-reload-look loop paid that round trip. Pending edits there flip the trade back: this session's change would mix with unreviewed work, so the worktree's isolation earns its cost again.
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
  -
-
  - Covers the clipboard too: a 📎 notice once went out with no `pbcopy` behind it, so the user would have pasted whatever the clipboard held before.
  -
-
-
  -
  -
  - Close the session from a hook rather than asking for `/exit`: by the time `x` lands the user is done, so a manual exit (or Ctrl+D twice) is pure friction. The hook sends SIGTERM, which restores the terminal the same way Ctrl+D does but exits 143, so it first touches the marker `claude_run` exports; the wrapper then counts the kill as a clean finish and still minimizes and closes the tab.
    - `xx` promises to touch nothing in git, so it can't wait on a pull request the way `x` does; the mark's content is the only thing the Stop hook can read to tell the two closes apart, since both write the same file. A land on a pull-request-only repo otherwise stops at local master, where the session's close would discard the only reminder that the commits never left the machine.
  - The hook can't tell a finished close from a paused one: it only checks whether the mark exists when a reply ends. Reading `x` as "close" invites writing the mark first, but a bare `x` on a dirty tree routes the commit through the skill's pick list, and that pick ends the reply. Ordering is the only thing keeping the land whole, so the rule spells it out.
  -
  -
  -
- Hammerspoon is already installed and bootstrapped by this repo, so a hotkey or automation there costs one Lua file. Left off the list, an answer reaches for heavier options (a third-party app, a Shortcuts workflow, a launchd job) and skips the one already in place.
- An edit spread over several saves (a function and its callers) leaves the file broken between saves, and a reload on each save throws there, which brings Hammerspoon's console to the front. So the hook records each live Lua edit in a hold file in the session dir, `reload_on_config_change.lua` skips its reload while any fresh hold exists, and the hook's Stop half releases the hold, reloads once and reads the console, staying silent on a clean load. A hold untouched for ten minutes stops counting, so a session that died mid-reply can't freeze reloads. A hand-run `hs -c 'hs.reload()'` on top of that adds a second reload and always exits 69, since the reload tears down the message port the call is waiting on; read as a failure, that exit sends the session chasing a reload that already worked. Both reloaders watch only the main checkout: the watcher follows the folder Hammerspoon loaded its modules from (`~/.dot-star`, a symlink to the main checkout) and the hook acts only on files under that same real path, so a save in a worktree reloads nothing.

## Shell commands

-
-
  -
  -
  -
  -
- `tail -40` can't know which lines are the last 40 until the command exits, so it prints nothing for the whole run: the reader can't tell working from stuck. `head` streams but ends the run early, since the command dies on its next write once `head` exits. A background task's output file fills as the command writes, so reading it mid-run is the progress report.
  - The trim was the point of the pipe; moving it to after the run keeps the short read without hiding the progress.
  - The hook checks only each command's last stage, so a trim that feeds a later stage still gets through; the rule binds that case too.
-
-

  ```




  ```
- A `ca` prompt hands over what is pending at that moment, never what shows up after: `record_pending_paths_when_commit_all_requested.py` saves those paths so the `git add` check in `block_rule_breaking_tool_calls.py` trusts them, while a file the user starts editing mid-commit still prompts.
  -
  -
  -
    -
    -
    - Say who, not just that someone did: a report of stray paths with no name leaves the user to hunt the session down. `record_session_when_root_edited.sh` (a `PostToolUse` hook) touches `<git-common-dir>/claude-root-sessions/<session_id>` on every Edit/Write into a main checkout; the script reads those against the live session registry. Writes through Bash go unrecorded.
-
  -
  -
- IPython colorizes its output and tracebacks, which pays off on every run the user watches, not only an interactive session. Commands Claude runs itself aren't suggestions, so they stay out of scope.
-
-
  -
  -
  -

## Writing style

-
  - Conditionals are what make a file code, whatever its extension: a workflow `if:` reads like an `if` statement. A flat config stays out of this line but not out of code-style.md, whose config-list rules bind it anyway.
  -
  -
-
  -
  -
  -
    - A bare `Mark` opens a noun phrase (a mark, the mark), so it stays on the bad list, but `Mark <todo> done` reads fine: it frames the commit as finishing something, where checking a todo off only names the checkbox. Scoping the exception to that one form keeps it from reopening `Mark` as a general leader.
  -
  -
-
- The rule names the principle rather than another case: the existing splits each covered one kind of code, so a date embedded in a context doc's paragraph had nothing to catch it. A reviewer reading a refresh then sees a whole paragraph rewritten and has to hunt for the one value that moved.
  - These values change because the world outside the file changed, not because the writer rethought the sentence, so they move on a different schedule than the prose holding them.
  - A list grows when the code grows, not when the outside world changes, so the date and version examples above didn't read as covering it. Its schedule is still its own, separate from the sentence holding it.
  - The one-line-per-paragraph rule above makes each paragraph a single diff unit, which is what turns an embedded value into a full-paragraph rewrite.
  -
  -
  -
  -
  - The earlier rules stay as the mechanics for their surfaces; this line ties them to one idea so a new surface inherits it.
- A reader skimming a log or a PR list takes the headline as what the change does. A subject led by "fail" or "stop" reads as if the change breaks something, even when it fixes it. Naming the outcome also tells the reviewer what to check for.
  -
  -
- A person reads every one of these surfaces, so the rules beneath serve that reader. Instruction docs were the old scope, but the cost is the same in a README, a PR or a chat reply; scoping the rule to one surface let the others slip through.
  - A packed bullet makes the reader find where each fact ends before they can weigh any of them.
    - Each expansion the reader does in their head is work the writer should have done once. A shorthand like `X then 1, 2 or 3` reads as one fact but holds several, so it slips past the one-fact test until the reader stops to unpack it.
      - The Fail packs two lists the reader has to pair up by position.
      - The Pass spells each pairing out whole, chord included, so every line stands alone.

        ```
        -
        -
        -
        ```
  - The joining words are where a second fact hides, so scanning for them catches the splice at write time instead of in review.
  - The bullet rule only bound bullets, so the same packing slipped through whenever it sat in a paragraph. A paragraph of independent rules is a list that lost its markers.
    - Widening to every paragraph was tried on two skills: rule lists read better split, but arguments lost the contrast that made them one point, and most prose in the instruction docs would have broken the rule.
    - Independent rules survive losing a neighbor; an argument's sentences lean on each other, so a deletion leaves a dangling `but` or `so`.
  - Whitespace, tables and diagrams are the aids the old instruction-docs rule offered; they still apply, now as optional extras beside the one-fact rule.
-
  -
  -
  -
- The `.md` is what gets loaded and run against the work, so it stays short enough to scan; the why behind a rule is what a human reviewer (or a later edit) needs when judging whether the rule still holds. Inlined, it would bloat the `.md`. Keeping it on the same line number makes the lookup mechanical: open both files side by side and line N explains line N, with no anchors or cross-references to rot.
  - Creating on first touch rather than backfilling every doc at once spreads the cost across edits that already have the context in hand. Backfilling cold would mean inventing reasoning for rules nobody is looking at, much of it inferred.
    - Folded into the change, the companion's first appearance is a file of hundreds of bare markers with the few reasoning lines buried somewhere inside, so a reviewer can't see which rules the change explains. The skeleton is the same move as the refactor-first split in Principles: the scaffold commit is verifiably empty of claims, and the change then diffs as one reasoning line per doc line it touches. A brand-new doc has nothing to scaffold ahead of it, so the split would only add a commit.
  - A matching shape is what keeps the side-by-side read aligned: if the `.meta.md` loses a line or a nesting level, every line after it explains the wrong rule. Keeping the markers even on an empty line keeps the `.meta.md` renderable as the same outline, so a reader skimming the `.meta.md` sees the `.md`'s structure. A blank stays blank because prose on a blank `.md` line would explain nothing and would merge paragraphs in the rendered `.meta.md`.
  - The `.md` is trimmed on purpose, so the `.meta.md` is where the cut material goes; no length cap there means trimming the `.md` never costs the reasoning. Optional because a required line gets filled anyway: with no real why in hand it turns into filler or a guess that reads as settled. A bare marker keeps the alignment and claims nothing.
  - A credit adds no information: every line in these docs is the user's rule, so crediting it to the user is true of every line, and git history already records when a line changed.
  - The first draft covered every `.md` minus a deny-list, which reached too far: Claude edits markdown in repos that never chose this convention, and a README there would sprout a `README.meta.md`. Some directories also load every `.md` they hold, so `commands/commit.meta.md` would register a `/commit.meta` slash command. An allow-list of the instruction-doc locations avoids both and the files the deny-list named (memory files indexed by their own frontmatter, todo lists churning by the hour, throwaway plans and scratch) fall outside it for free. A meta of a meta would recurse forever.
  - The hook makes the rule hard rather than remembered: a text-only rule slips the first time a session is busy. PostToolUse can only add context, not block, so it nudges right after the edit, the moment the `.meta.md` is cheapest to fix. The loader exclusion exists because `~/.claude/CLAUDE_*.md` is a glob: a `CLAUDE_foo.meta.md` would otherwise inject its reasoning into every session and push the payload past the 10KB hook cap. The mention hook globs `ai/contexts/*.md` the same way, and a `.meta.md` explaining a `claude-mention:` marker would quote that marker and become a mention target itself. The credit check rides in the same hook, since the `.meta.md` is open and cheapest to fix at that moment.
-
-
- A speaker label quotes as surely as quote marks do, so a pointer after one reads as the speaker's own words. Repeating the text costs a few words; a pointer costs the reader a jump back up the reply to rebuild the row.
  - Quote marks promise the speaker's exact words, so a reader repeats or cites the text as theirs. Agents paraphrase while copying and hand retyping drops characters, and the slip surfaces only when someone compares it against the source, often after it has gone out under the person's name.
  - A visible mark keeps the unchecked quote from passing as checked once it leaves the session that knew its status.
  - Spot checks measure how reliable the copier was, not whether any particular unchecked quote is right, so the unchecked ones stay open work rather than an accepted risk.
-
-
  -
  - Fixture ids don't read as illustrations, so the parent rule slid past them: a value copied from dev data looks like plain test data yet names a real customer.
  - A word from the triggering source feels invented because it's already generic-sounding and fresh in mind, so the parent rule's "real data" test slides past it; checking where the word came from catches what checking how it sounds misses. A gloss explaining who a feature is for reads as description rather than example, so it skipped the check; it carries the prompt's situation into the repo all the same, and the user's own words are the source most often lifted.

## Styles





-
- The reminder hook fires on a write, so a name pitched in chat or waved through in a review went out with the guide unread. Limiting the rule to creating files excused both.
- Covers layout mechanics that apply to source and tests alike, so it is injected on every `.py` edit; the docstring, typing and test guides each cover a narrower topic.
-
-
-
-

## Input

-

  The prompt-time hook matches a whole-message token only when it fills the prompt or a `;` clause, so a mid-sentence use injects nothing; the index keeps every token in view so Claude knows to look it up.

  A fork's first prompt usually answers a menu the parent session just rendered, but that menu sits in another session's transcript, so a check of this session alone finds no offer and falls through to the table or to asking.



-
  -
  -
- A word left over after the match is the cheapest clue a request carries. Reinterpreting it to fit the first candidate in view throws that clue away and builds a whole answer on the wrong project, while one search across the listed places costs a single tool call. An empty search is the same signal as a misfit: the term names something real outside the files searched. The places live in a personal doc because they name personal repos this public file can't; the rule still reads whole without that doc. A nickname rarely matches the code's own name, so the stem and the noun find it where the whole phrase can't.

## Output

-
  -
  -
  -





-
-
-
- Output gets read or pasted as-is, so `&lt;name&gt;` reaches the reader as junk; square brackets survive markdown and still read as a slot.
-
  -
  -
  -
  -
  -
  -
-
- Stacked negations (`avoid` over `no X`) cancel on a skim, so the reader can't tell whether each item is something to do or to leave out, and has to ask.
  -
  -
-
  - The word sounds alarming and makes the event seem worse than it was; naming the mechanism tells the reader what happened without that alarm.
- Scoping the rule to prose left menu rows outside it, so a trimmed menu parenthetical shrank a commit to its bare hash right where the reader decides what to do with it.
  -
  - A reader on GitHub or Jira clicks through rather than running `git`, so a plain hash there sends them searching the repo for it. The unstyled-hash line above read as covering every surface the rule lists, PR text included, so a drafted PR reply copied its bare `(1234567)` over the linking rule in a personal context doc.
  - Wrapping such a subject in single backticks makes it switch between code and plain text at every inner backtick, and the renderer trims the spaces at each span's edge, which glues neighboring words together. The double-backtick delimiter is CommonMark's own route for code that contains a backtick, and the inner spaces keep a leading or trailing backtick in the subject from merging with the delimiter.
  - A hash looks like the short handle the trim rule keeps, but the subject is the only part a reader recognizes, so trimming it cuts the load-bearing words.
  -
  -
-
  -
  -
- A comma every three digits lets the reader take in the magnitude at a glance; a bare `3725` is a run of digits they have to count before they know whether it's an hour or a day. Formatting at render time keeps the stored value a plain number, so math and comparisons never trip over a string. Pinning the locale keeps the separator a comma on a device set to a locale that groups with periods or spaces.
  - A comma turns an identifier into a quantity: `2,026` reads as a count rather than a year, and a grouped port or id no longer pastes back into the place it came from. A parser expecting a bare integer rejects or misreads the grouped form.
- A reader counts the keys in a chord by counting the names, so every extra name adds a phantom key. The spelled-out word lands fastest, since not every reader knows the key glyphs by sight. A glyph printed on the keycap helps the reader find the key, so it rides along in parentheses without counting as a key of its own; a glyph the keyboard never shows (Shift, Return, the arrows) gives them nothing to match.
  - Parentheses mark the glyph as a gloss on the word; set side by side with only a space, the glyph and the word parse as two keys.
  - A bare backtick in chat opens a code span that runs to the next backtick, swallowing the line breaks and bold markers between them; an asterisk or underscore can open emphasis the same way. The keycap gloss isn't worth a broken message.
  -
  -
  - A stack of long chords is where the form is most tempting to shortcut, so the example shows it holding up at length: every key named once, glyphs only where the keycap prints one.

    ```

    -
    -
    -
    ```
-
  -
  - A direction word is a pronoun for a place: it binds to whichever party the reader stands in. It bites wherever something moves between two parties, since the same flow is incoming to one and outgoing to the other.
  - A branch name is a category noun with two members once a remote exists: the local branch and its remote-tracking copy drift apart between pushes. Lands and promotes move only the local branch, yet "on master" commonly reads as "pushed", so a bare `master` costs the reader a turn asking which one.
  - A description fits any repo of that kind, so the reader has to ask which one before approving a commit or opening the file. The rule stops at chat because committed text may need to keep a repo's name out.
  - An id says nothing about what it identifies, so a reader binds it to whichever kind of record sits nearby: a bare institution id beside talk of members reads as a member id. Naming the kind once isn't enough, since each later mention can land beside a different noun.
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
  -
  -
-
  -
  -
-
  - A list of six decisions holding options numbered 1-13 made `6` mean two things and the suggested reply `1 4 6 8 10 12` mixed both levels.
-
  - A parent row counts as much as a sibling: a variant row that names only its delta still sends the reader up the tree to rebuild the option.
  - Matching text costs nothing to skip while scanning down, since the eye passes over a repeated prefix and lands on the part that differs. A shortcut moves that work into the reader's head.
  -
  -
  -
  -
  -
- A "both" option looks like strictly more for no extra price, which makes it the reflexive pick even when the two halves overlap, conflict or double the review. Naming the cost turns it back into a real tradeoff the user weighs against the single options; naming the gain too keeps that tradeoff balanced, since the case for both isn't always just "more" (the halves may cover different failures, or one may only be safe with the other). Stating both inside the option keeps them beside the pick instead of in prose the reader skips on the way to the list.
-
  -
  -
-
  -
  - Chat renders terminal colors close to the real thing but not all of it (some escape codes, the user's font, the real terminal width), while the script draws exactly what ships; `wf` turns each round of tweaks into a save instead of a new paste. `AskUserQuestion` renders none of it and its dialog is slow to answer.
    - Seeing every option at once shows the spread and the outliers, but neighbors color the judgment.
    - Judging one option alone, where it will actually sit, is how the final call gets made; the rounds keep a yes from being a commitment until the field narrows.
    -
    - The script already knows the answer when the last round ends, so having the user carry it back to the chat adds a step that decides nothing.
      -
      - A finished background command wakes the session on its own, where a file alone sits unread until the next prompt. A leftover file from an earlier run would end the wait at once with the old winner.
      - Finishing the rounds is the decision, so asking again brings back the round trip this removes.
    -
    -
  -
- Box-drawing glyphs misstate spacing, proportion, type and color, so a text sketch of a browser or print layout looks right in chat and is wrong where it ships.
  - Chat renders markdown and text diagrams for real, so a chat sample of them is exact; escape-code colors and widths don't survive the chat renderer, so they moved to the bake-off script.
  -
  - The number in the filename keeps the one-address rule intact when the samples live outside chat.
-
-
  -
  -
  -
    -
    -
  -
  -



  ````




  ```

  ```
  　 -
  　 -
  ````
-
  -
  -



  ```

    2.
    3.
  ```
-
  -
  -
  - The `❯` is a single thin glyph that's easy to miss in a dense list; a medal reads as "the winner" with no legend. It sits after the number, not beside the arrow, so the double-width emoji never pushes the pick's number off the column the other rows line up on.
  - The reader lands on the top row first, so the option the reply backs belongs there; a pick buried mid-list makes the reader hunt for the ❯, and a lead-in saying "first" over it contradicts itself. Order by rank, never by when an option was written: the user's own draft is a baseline, so it sits wherever its rank puts it.
  -
  - Most readers skim, so a version that hits weaker on the first pass never gets its point across, however precise it is. Precision a reader needs can go in a later sentence; a punchline split by an aside can't be repaired later.



  ```

    2.
    3.
  ```
-

  ```



  ```
- The grid lets the reader compare options across a row at a glance, where a gains/costs paragraph per option makes them diff two blocks of prose. Signal lights read faster than `✓`/`✗` when scanning down a column, so `🟡` gives an in-between cell (a "may miss it") a value of its own instead of forcing it to pass or fail. The grid shape once lived only in the `w` and `tcomp` shorthand entries, which load only when typed, so a grid built without the token went out with bare cells.

  ```




  ```
-
  -
  - A dash reads as a note, so a finding parked under one is a finding the reader can only name by quoting it.

  ```
  1.
  2.
     -
  3.
  ```
- The principle is one meaning per number, wherever the second numbering comes from; nested lists are only the most common source.
  - Candidates Claude generates (files, mockups, drafts) get numbered as they're made; those numbers drift from the option order once the list is re-sorted or a later batch starts mid-sequence. Acting on the wrong reading ships the option the user didn't pick. The reply doesn't show which reading Claude took.
  -
  - The test is whether the sub-point would stand as a finding on its own, not whether it sits under a parent. Lettering costs nothing when nobody replies to it; a dash costs a quoted line each time someone does, so the tie goes to the letter.



  ```
  1.


  2.


        -
  ```
-

  ```

  ```
-
  >
  > >
-
-
-
  -
    >
    >
    >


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
    - A letter gets typed the way the menu shows it, so a capital `[O]` row would open a folder instead of picking the option. The clash outweighs `o` reading as `0`, since the rest of the word sits beside the bracket.
    -
  -
    - Hand-counted padding keeps going wrong even with these steps written down and a hook checking: it gets copied from an example whose longest label differs. The script imports the hook's regex and width count, so its output always passes the hook.
    -
    -
    - The label row is still a row the eye scans down the parenthetical column, so it pads like the rest; its tree rows sit one indent deeper, where the parent column can't reach them.
    -
  -
  -
    1.
       - A yes/no question has no `or` for the next check to find, so a plan's go-ahead went out with no token to reply with and hid the partial and revise answers.
         -
         -
       -
       -
    2.
       -
    3.
    4.
    5.
    6.
    7.
    8.
    9.
    10.
    11. Mirrors item 9: the versions rule stood alone outside this list, so it got applied only when remembered and the row went missing from messages that laid out candidate edits.
    12. Mirrors item 11: a rule standing alone outside this list gets applied only when remembered.
    13. Mirrors item 12: a rule standing alone outside this list gets applied only when remembered.
- An optional step is still a command the user runs; a trigger tied to a couple of phrasings lets a softer lead-in slip past every rule beneath it.
  -
  -
  - A `!` command's output lands in the conversation, so Claude can verify the result (a deploy landed, a test passed) without the user pasting it back; a new terminal hides the run and turns the check into a round trip. A `!` command runs with no keyboard attached, so a `read` prompt, password ask or full-screen program gets nothing and silently skips or hangs, and a command that never exits would pin the session's prompt.
    - A confirmation prompt guarding a dry run exists only so a human reviews the dry run. Once the user has reviewed it in the conversation, the prompt has done its job, and answering it ahead of time keeps the run visible instead of exiling it to a terminal just to type one letter.
  - Claude runs its own commands inside the worktree, so a `HEAD` or relative path looks right from where Claude sits and resolves against a different checkout once the user runs it. A push built on `HEAD` from the main checkout sends local `main` to the PR branch, which empties the PR and makes GitHub auto-close it; reopening fails until the real commits are pushed back.
    - Each end of a push resolves on its own: a hashed source with an unpinned lease still overwrites whatever the remote moved to, and a pinned lease with `HEAD` as source still pushes the wrong commits.
  -
  -
    - Most blocks target the command's shape, not its goal: a shell redirect where `Write` is allowlisted, a `cd` prefix or a pipeline that drags an allowlisted command into a prompt. Reshaping the call finishes the work in-session; jumping to the script on the first block hands the user a paste for work this session could have done.
    -
    -
  -
    -
  - Tying the destination to the clipboard notice leaves an uncopied command with none, so the reader has to ask whether a bare block belongs in a shell or at the Claude prompt.
    -
    -
    -
    -
    -
  - The user copies other things between turns, so a copy from an earlier turn may be gone; a claim made from memory of the `pbcopy` sends them to paste the wrong thing. Copying again on a mismatch makes the claim true rather than only checked.
  -
  -
  -
-
  -
  -
  -
  - Typing a `cd` per candidate is the step left between building the repos and reading their diffs; a tab per repo leaves only `d`. Focus returns to the session's tab so the reply carrying the paths stays in view.
  -
- Some choices can't be judged from a description, only by living with the result, so picking one up front is a guess. A switch lets the user rule out the clear losers now and change their mind later without another build.
  - The row is a proposal the user can accept with one letter, so it has to say exactly what gets built.
    - Every kept option is code to build, test and maintain.
    - The default is what runs if the user never touches the switch, so it has to be the best guess.
  - An option that needs a code edit to change is just a constant: the user has to come back to a session to try the next one.
  - The user can only try the others if the commands are in front of them.
  - A row on every list is noise the reader learns to skip.
- Asking for another round is the sign that the angle may be the problem rather than the wording, which more options at the same angle can't fix.
  - A row on every list is noise the reader learns to skip.
  - One definition serves both the row and the typed token, so the two can't drift. A picked letter reaches the shorthand hook as a bare `r`, which the hook reads as retry, so the `rf` entry never gets injected on that path.
-
  - The pick exists to choose wording, so a subject with fixed wording has no pick to protect.
  -
  -
    -
    -
    -
- Opening on the condition keeps fold from reading as a fixed companion of commit: a `beside every` wording made the row automatic, so the reflex hunted for a target instead of testing whether the change had one.
  - A row whose caveat argues against it shows the test already ran and failed; offering it anyway hands the user an option they should never pick.
  -
  -
  -
- A partial read looks like a full one: the subject-draft tree shape sits past the first few thousand bytes, so a capped read misses it and the menu gets drafts in a fence, missing their `[cN]` tokens and tree glyphs.
-





    1.
    2.
    3.
    4. Fix at the source applies to menus too: a cause the session could fix is in scope now, so it gets an accept token rather than only a todo.
    5.
    6.



  A wide row label shifts every parenthetical, so the extension names both sides explicitly rather than leaving the collision rule to catch it.





  A lone ⚡ row either bundles both fixes or leaves the cause to 📋, so the source fix never gets a do-it token of its own.



  A lone `[n]ow` or `[i]mplement` beside a separate question, or a default the user has to override, costs a turn: they answer the question, then send `n`. A choice parked in a row's parenthetical (`your pick of option 1 or option 2`) costs the same turn, since the user has to invent a token like `i 1`. The rule names every action row rather than listing ⚡ alone, because a rule naming one row reads as excluding the rest. The digit suffix follows the `[cN]` commit drafts, where a sub-option shares its parent's letter without counting as a collision. The label row drops its own `[n]`: a bare `n` would leave the choice unmade, so it's ambiguous, while the label still shows which action the variants belong to. Each variant row repeats the job rather than leaning on the label, so it reads whole when scanned alone. A typed `n` still arrives sometimes; asking costs one turn where a guess can build the wrong variant.









  >
  >
  >
  >
  >
  >
  >



  >
  >
  >
  >
-
-
-
-
- A pie contest is the classic bake-off; 🥖 already means "bake" (strengthen a rule), so the contest needs its own glyph.
-
  -
  -
  -
  - A hands-off request tucked behind a 🛠️ line reads as narration, so the user keeps typing and spoils the test. A raised palm says stop at a glance, before the sentence is read.
    - The chat line only reaches a user who is looking at the chat; a test usually runs while they're typing somewhere else.
      - A fixed sleep can end mid-sentence, so the count restarts on every keypress.
      -
  - A ✋ with no all-clear leaves the user waiting on a test that already ended, or guessing and spoiling one still running. A rock-on hand answers the raised palm, so the pair reads as stop and go at a glance.
  -
  -
  -
  -
  -
  -
  -
  -
    - The work being undone is exactly what the reader still needs, so a neutral heads-up hides it; a ⏳ with a do-it token lets one reply finish the job instead of a pushback message.
  - A step an earlier turn already ran costs the reader nothing, yet "a step skipped" in the 🔴 line reads as matching it; a calm marker of its own keeps an already-banked commit from flashing a bright red alarm.
  -
  - A gap names a risk, not a failure: 🔴 would cry wolf over code that works today, and 🟡 already means caution in pass/fail checklists, so borrowing it for a sentence blurs the two scales. The bug emoji says what the gap lets through.
  - An unmarked recommendation in prose gets skimmed past. The medal already marks the pick in numbered lists, so prose reuses it rather than teaching a second glyph.
    - A bracket menu has no ❯ row to mark the pick, so a medal above one says "this is the pick" and leaves the reader to find the row. The row's own emoji on both pulls the eye from the reason to the option.
  - A caveat on a pick is the sentence the user most needs to see before replying, yet none of the other categories fit it: 🔄 changes nothing about the decision, 🐛 names a missing check and 🔴 claims harm. The hook is the catch, so the reader spots the tradeoff at a glance.
  - 🔴 read too harsh for a finished commit waiting to land: it signals damage where nothing is wrong. An hourglass says "waiting on you" without alarm, and it matches the ⏳ already labeling the unstaged later commits of a series menu.
  - Narrowed from "a step skipped" to a needed step left undone: a step skipped because it already happened is the 💾 case above, and a red alert over it trains the reader to ignore 🔴.
  - Traffic lights read well as a weight scale over a list, but red at the top made a design point for unwritten code look like something already broken. Orange keeps the scale and still ranks above yellow without the alarm.
  -
  -
  -
  - A closing verdict is the line the reader most wants, yet a landed worktree as the only example let one go out bare. Naming the verdict covers it in any reply.




    -
    -




    - A status reply lists its steps before the verdict, so a checklist after it would repeat them.
    -
    -
    -
    -


    -
    -
    -
    -


