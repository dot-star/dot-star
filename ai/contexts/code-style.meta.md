#



-
-
-
  -
  -
  -
  - A workflow has no `elif` or `return`, so the chain wording alone reads as Python-only; one step per `if:` is the same idea in a CI file.
    -
    -
- A loop puts each step on its own line; a comprehension packs them into one expression the reader has to unpack, and a conditional one hides its branch. No exception clause: "when the loop makes the intent obvious" let any comprehension pass, since every writer finds their own one-liner obvious. Generator expressions get their own name: strictly they aren't comprehensions, so naming only `any` and `all` let `sum(...)` or `"".join(...)` pass a literal reading.
  - One loop states the iteration once and keeps each item's work for every collection side by side.
  -
  -
- A false match depends on whatever address or clock value the run happens to print, so it shows up as a rare flaky test or a silently dropped record rather than a reproducible bug.
  -
  -
  - Word boundaries around the value look like the fix, yet a process id or a line number can still equal it.
  - Some libraries raise one exception type for every failure, which leaves the message as the only signal.
-
-
  -
  -
  -
-
  -
  -
  -
- Lives here rather than in a Python style guide because keyword arguments read the same in every language that has them (Python, Kotlin, Swift, Ruby). Sits beside the no-defaults rule, whose Pass example already called by keyword without saying so; stating it outright makes the habit a rule instead of an inference from an example. "Each call you write" scopes it to new and touched call sites, per touched code self-heals, so untouched callers stay as they are.
  - A bare `True` is the case that hurts most: nothing at the call site says what it switches on.
  -
  - Names only the cases where a keyword is impossible, so "it fits on one line" or "the argument is obvious" never reads as an exemption.
-
  -
  - Leads with both gaps: a headline opening on "stay flush" and "no blank line" read as the whole rule, so the blank above got skipped.
    - Was "fine, and preferred, when it opens a new logical stanza", which left the blank to judgment and let comments land flush. Defaulting to always takes the call away.
      - Names the misreading the blank prevents, so the rule reads as grouping rather than cosmetics.
      - A comment opening a block or file has only the opener above it, so a blank there separates nothing.
      - Replays of a flush-neighbor edit left an untouched comment flush under new code: the blank was treated as part of the comment being written, so only the edit's own comments got one.
    -
-
  -
  -
  -
  -
  -
  - A mapping list is scanned by key: a reader hunting for what one key does runs an eye down the key column, which a verb-first entry buries mid-line.
-
- The refactor principle's trigger (a name narrower than what the code now does) decides when to rename; this rule decides what to rename to. Widening an inventory name only meets the trigger until the next change, so the trigger fires again and each rename drags its references, symlinks and history along. A role name stops the trigger from refiring, the same way the comment rule above keeps a retune from dragging a comment edit.
  -
  - Retreating from the contents to a word that groups them passes a quick read of "role", yet it still claims something about every member, so the next misfit renames it again. A name pointing at what decides membership claims nothing about the members, so no addition can make it wrong. The second failure is the one a fresh read misses: a word true of everything in scope reads as a role because nothing contradicts it, yet it can't say which items the thing acts on. Listing the mechanism as one option among categories still lets a category win the pick, so the clause makes the mechanism the default.
  -
  -
-
  -
  -
  -
  -
  -
  -
- The comment rules above say how to write a comment and what to cut, never when one is owed, so a function whose name hides its branches could ship bare. A dispatcher's name names the dispatch, not the jobs; without examples the reader has to read the `if` and then each callee to learn what one call does. The examples fit the cap, since a sample the reader scans doesn't count as prose.
  - A dispatcher modeled on an uncommented sibling inherited the sibling's silence: copying the local shape gave no prompt to write the header.
-
- A multi-line computation nested in a string, argument or test hides the outer line's shape: the reader has to find where it closes to see what the line does. The line-count trigger needs no judgment, so the common case can't be argued away as obvious; the opaque trigger catches one-liners that still need decoding. Clear one-line nesting is exempt because naming it adds a line and no meaning.
- Single quotes in prose read as apostrophes and blend into the sentence, where double quotes mark the value off at a glance. One quote style across every message also lets a reader (or a grep) find values the same way everywhere.
- Generalizes the trailing-comma rules below to any sequence, string concatenation included, where no formatter adds the terminator. The extra `""` line makes a reorder diff as a pure move.

  ```




  ```
-

  ```




  ```
- Mark block boundaries with whitespace: under indentation alone the eye has to hunt for the next entry's dash to see where one block ends. The lone-entry clause exists because a one-entry file has no spacing to copy. A gap above the first entry would split the list from its key. One-line entries need no gap, since each dash already marks a boundary.

  ```






  ```
- Keep a signature change line-addressable: on one line, dropping a parameter rewrites the whole `def` line, so the reviewer has to compare the old and new lines to find the one parameter that changed. The trailing comma also holds the shape in place, since formatters (ruff, black, prettier) treat it as a "magic trailing comma" and keep the list expanded instead of collapsing it back onto one line. A lone parameter (`self` on a method being the common case) stays inline: expanding it would triple the line count of every such signature, which costs more than the one rewrite that happens when a second parameter arrives. `self` counts toward the two because it takes a slot in the parameter list like any other parameter.

  ```




  ```
- Fit the layout to the entry count, never to the line width: a formatter explodes a literal only once it busts the limit, so two literals of the same shape land one exploded and one crammed depending on how long their values run and the reader can't compare them at a glance. One entry per line also makes adding, removing or retuning an entry a one-line diff, the same reason parameters split. The trailing comma is what keeps the formatter from collapsing the literal back. A nested literal crammed onto one line makes the reader count brackets to learn its shape; exploded, the indentation draws the shape. Each literal still gets counted on its own, so a one-value leaf (`[item]`) stays inline instead of tripling the line count for nothing.

  ```






  ```
-

  ```




  ```
