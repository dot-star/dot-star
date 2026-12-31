# Todo banking

Loaded on demand: the loose-end rule in the Output section of `~/.claude/CLAUDE.md` points here before any banked todo gets written, and `remind_style_guide.sh` injects this path on every write to a `todo.md`. Section names below (Writing style) refer to that file.

**Where the entries land**, resolved in this order, first hit wins:

1. A personal record, when the todo can't sit in the repo: the repo is public, the `todo` mention doc maps it, or the user calls the todo personal. The entry goes to that repo's personal planning workspace, a `todo.md` kept in a personal repo. The mention doc (its pointer is injected on any prompt saying `todo`) maps each such repo to its workspace and names where an unmapped repo gets a new one; read it before writing.
2. A TODO section in the markdown beside the work (`todo.md`, `CLAUDE.md`, `README.md` in the directory being edited).
3. A TODO section in the repository root's markdown.
4. Neither exists: create `todo.md` at the repository root with a `# todo` heading.

Match a heading case-insensitively (`# todo`, `## TODO`, `## Todo`) and append to the end of that section, never the top; existing entries were banked first and keep their slots. Never sort the file by label: the `todo` render sorts, so reprioritizing an entry edits its label line without moving it.

**What each entry carries:** one entry per loose end, shaped like the entries already in that section (bullet marker, sentence vs. fragment), leading with an action verb per the TODO rule in Writing style. Spell out the context the chat message carried implicitly (`file_path:line_number`, what's wrong, what "it" refers to), since the reader picking this up months later has none of this session.

**Bank the idea, never the plan:** a todo holds the idea and the details belong to whoever picks it up.

- Keep the entry at the level of the point being banked: the latest wording the conversation settled on, when it got trimmed.
- Give the reader enough context to recognize the task: the file, what "it" refers to, what's wrong (a diagnosed cause included).
- Leave out the plan worked out along the way: counts, methods, a fix or technique found, a guess at the cause.
- Keep only evidence the reader can't gather again: a one-time observation (the date a storm was missed), never a measurement they can rerun.
- Keep a decision already made, with its reason in one clause: a path ruled out, a comparison settled by eye, a fix switched off.
- Keep the condition that makes the task done, or worth doing at all: a cost that decides it, a step whose skip breaks something.
- Apply this when banking a new entry; trimming an existing one is its own change.

**Keep the head line short and put the detail beneath it**, so each change touches one short line in the diff. The head line names the task and carries any checkbox; context, steps and findings go on indented lines below it, ahead of the labels (see the example below). Give a rechecked fact (a version, a disk reading, a `seen` date) its own line.

**Label every entry on two scales**, one label per line at the entry's end, so retuning one leaves the other's line untouched in the diff. `P#` is priority, when the task gets worked. `S#` is severity, how much the problem hurts while it sits there. The two are independent: a cosmetic label that takes one line to fix earns a high priority at a low severity, and a real annoyance nobody but the developer hits stays low priority. Assign both while banking, weighting priority toward effort-to-payoff (a cheap fix with a visible result ranks high even when trivial); the labels are a starting point the user corrects by hand, never a record of a decision. Rendered example:

```
- [ ] Fix the settings button needing two taps to open the modal
  The first tap should open it.
  P2
  S3
```

| P | Priority: when it gets done |
|---|---|
| P0 | Drop everything |
| P1 | This week |
| P2 | Next up |
| P3 | When convenient |
| P4 | Someday |
| P5 | Only if it gets cheap |

| S | Severity: what it costs while unfixed |
|---|---|
| S0 | Shows wrong output as correct, or the thing is unusable |
| S1 | A core path is broken with no workaround |
| S2 | Broken, but a retry or a workaround gets past it |
| S3 | Degraded: friction, misreads, extra steps |
| S4 | Cosmetic |
| S5 | No defect; a feature that doesn't exist yet |

**File every entry under a goal or an area** when the repo holding the todo file has a `todo_objectives.md` at its root: add up to two lines beneath the `P#` and `S#` labels, `G: slug` then `A: slug`, with the slugs taken from that file. Rendered example:

```
- [ ] Shrink the home page images
  P2
  S3
  G: speed
  A: looks
```

- Add the `G:` line only when finishing the entry moves that goal toward its `Done when:`.
- Add the `A:` line only when the entry belongs to a different area than the one listing its file under `Default for:`.
- List a new todo file under one area's `Default for:` in the same edit that creates the file.
- Never add, rename or reorder a goal or an area unasked.

A file whose entries don't yet carry labels gets both tables added above its entries in the same edit, so a bare `P2` reads to the next person; its existing entries stay unlabeled until a backfill of their own.

**Backstop for a missed label**, covering each `- [ ]` entry of a `todo.md`:

- `inject_open_todos.py` (a `SessionStart` hook) counts every unlabeled entry and offers 🏷️ **`[la]bel`**; on that pick, add the missing lines in place and leave each entry where it sits.
- `remind_when_tool_call_breaks_rule.py` (a `PostToolUse` hook) flags an entry an `Edit` or `Write` just left unlabeled; label it before moving on.

**Retire an entry by what happened to its problem:** a checked box claims the work got done, so ask first whether the problem got solved or just stopped mattering.

- Solved, even in a different way than the entry described: mark it done, in the two commits below.
- Stopped mattering (the feature was removed, the plan was dropped): never check it off; delete the line in a commit of its own, worded per the obsolete-todo rule in `~/.claude/styles/commit-message-style.md`.

**Retire a finished entry in two commits, never one:** check it off where the work lands, then delete the line later in a commit of its own. A box that goes `[ ]` to `[x]` in the same diff as the work ties the work to the task it closes. A line that vanishes in that diff reads as a dropped task, and the record of what got done goes with it.

1. `- [ ] Fix the thing` becomes `- [x] Fix the thing` in the commit that does the work.
2. The `- [x]` line gets deleted later in a prune commit that touches nothing else, often sweeping several finished entries at once.
   - Prune only what got done: reread each `- [x]` entry before deleting it, since a box checked off on a workaround or a superseded plan can still carry an unfinished part (a cause left undiagnosed, a follow-up named in passing).
   - Split such an entry in a commit ahead of the prune: the done part keeps its `[x]` and the remainder moves to a new `- [ ]` bullet of its own, labeled like any banked entry. The prune then deletes only the `[x]` line, so the remainder never vanishes inside a diff that reads as pure deletion.

**Offer the prune** as 🧹 **`[s]weep`** whenever the todo file already holds committed `- [x]` entries.

**Run an accepted sweep in a forked background agent** with its own worktree, as `bg s` would, whether or not the reply says `bg`.
