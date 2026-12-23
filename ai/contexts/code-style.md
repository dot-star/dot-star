# Code style

Loaded on demand: the Writing style section of `~/.claude/CLAUDE.md` points here before any code gets written, edited or reviewed. A principle quoted below ("touched code self-heals") lives in that file's Principles section.

- Never write single-line `if` statements; always put the body on its own line inside braces (write `if (cond) {` then `return x;` then `}`, not `if (cond) return x;`).
- When consecutive `if` statements each end in `return` (or `throw`), chain them as `else if` rather than leaving them as separate `if` blocks; this includes side-effecting actions (e.g. `if ! git rebase master`) where chaining is possible. Plain side-effect `if`s without a terminating return stay separate.
- Give each case its own branch: unpack a guard that folds several cases into one condition (`and`/`or`, a negated `not in (...)` membership) into an `if`/`elif` chain, one case per branch, each with its own `return`. The packed form makes the reader expand the boolean in their head to learn which inputs reach which outcome; the chain lists them.
  - Fail: `if record is not None and record.owner not in (None, caller): return None` then `return record`
  - Pass: `if record is None:` / `return None`, `elif record.owner is None:` / `return record`, `elif record.owner == caller:` / `return record`, then a bare `return None` for the rest
  - Write the chain on the first draft, never as a follow-up split after review; a condition that needs a comment to say which cases it covers is the tell.
  - Branch a workflow the same way: one step per case, each with its own `if:`, never one step whose `if:` joins the cases with `||`.
    - Fail: one deploy step with `if: inputs.target == 'staging' || inputs.target == 'preview'`
    - Pass: a staging step with `if: inputs.target == 'staging'`, then a preview step with `if: inputs.target == 'preview'`
- Write an explicit `for` loop, never a comprehension or a generator expression, whatever consumes it (`any(...)`, `sum(...)`, `"".join(...)`): append inside the loop and branch with an inner `if` and early `return`.
  - Fill every collection that walks the same input in one loop, rather than one comprehension per collection.
  - Fail: `labels = {key: ("" if key in blank_keys else value) for key, value in rows.items()}`
  - Pass: `labels = {}`, then `for key, value in rows.items():`, then `if key in blank_keys:` / `labels[key] = ""`, `else:` / `labels[key] = value`
- Compare the field that holds a value, never the object's printed form (`str(obj)`, `repr(obj)`, serialized JSON). The printed form also carries memory addresses, timestamps and unrelated ids, so a short value matches by chance.
  - Fail: `if "12345" in str(event):`
  - Pass: `if event["tags"].get("tenant_id") == NOISY_TENANT_ID:`
  - Set a field where the object is created when none holds the value yet; matching a stricter pattern in the printed form only makes the false match rarer.
  - Search an exception's message only when the library gives no type or code to check.
- Prefer spelling out the cases over a regex group when they're few and known: `deploy`, `deployed`, `deploying`, not `deploy(ed|ing)?`. A group or alternation packs several cases into one expression that's harder to read, diff, and reason about; reach for it only when the alternatives are open-ended or too many to enumerate.
- Make every concrete subclass state its own answer for a base-class hook; never let one inherit a silent no-op default. A subclass that never addresses the hook otherwise behaves as if it had chosen the default, with nothing marking the omission.
  - Raise `NotImplementedError` (or the language's equivalent) in the base, so a missing override fails loudly at the call site instead of quietly doing nothing.
  - Override with an explicit no-op body in each subclass whose honest answer is "nothing to do", carrying a comment that names why that case is exempt.
  - Write that no-op body as an explicit statement (`pass` in Python, `{}` where the language needs nothing), never a bare docstring or comment with no statement under it. A body that only documents itself reads as unfinished, so the next reader "finishes" it by raising, breaking every caller that relied on the no-op.
- Make every caller pass each argument; never give a parameter a default value. A default hides the choice at the call site: the reader can't see the value and a new caller inherits one it never weighed.
  - Fail: `def render(theme: str = "dark")` called as `render()`
  - Pass: `def render(theme: str)` called as `render(theme="dark")`
  - Keep a default only where it keeps existing call sites unchanged (a new parameter on a widely called function) or a library signature demands one; every new call site still passes the value explicitly.
- Pass every argument by keyword in each call you write, wherever the callee accepts one. A positional value sends the reader to the signature to learn which slot it fills, and a reordered signature silently rebinds it.
  - Fail: `send_invoice(account, True)`
  - Pass: `send_invoice(account=account, dry_run=True)`
  - Keep a value positional only where the callee refuses a keyword: a positional-only parameter (a builtin like `len(items)`, a `/` in the signature) or a variadic `*args`.
- Two comment shapes:
  - **Block comments** (TODOs, design notes): blank line above and below.
  - **Line-doc comments** (describing the next line/pipeline): blank line above, none below.
    - Always put a blank line *above* a line-doc comment: the blank marks the comment as heading the group of lines beneath it.
      - Flush against the code above, the comment reads as annotating only the one line below it.
      - Skip the blank only where the comment opens a block (the first line inside a function, loop or brace) or the file: nothing sits above it to separate from.
      - Check the gap above every comment your edit borders, not only the ones you write: a line you add or change above an existing comment touches that comment's gap too.
    - Keep the comment flush with the code it describes: no blank between the comment and that code.
- Comments lead with WHAT (imperative verb + object) before WHY.
  - Good: `# Strip geometry lines around each gitk run. The file is symlinked and gitk rewrites them on exit.`
  - Bad (WHY first): `# gitk rewrites geometry lines on exit; strip them around each run so the symlinked config stays clean.`
  - Bad (noun-phrase title, no verb): `# Vim swap files`; don't pattern-match local title-style comments, the new line ratchets to the imperative form per "touched code self-heals."
  - The rule binds EVERY comment line, not just the first: each line of a multi-line comment leads with its own imperative verb.
  - Except a key→action or value→action mapping list: each entry leads with its quoted key, then ` - ` and an imperative sentence (`// "h" - Go to the previous day.`, not `// Go to the previous day with "h".`).
  - Before finishing any edit that adds or touches a comment, scan each new comment line and confirm its first word is an imperative verb, or in a mapping list its quoted key with an imperative verb after the ` - `; a continuation sub-line that fronts a value or noun phrase is the common miss.
- Never restate a value in the comment documenting it. The comment carries the purpose and the tradeoff; the line below carries the value. Naming the current pick (`# Retry three times before giving up` above `max_retries = 3`) duplicates it in prose, so every retune drags a comment edit along and a skipped edit leaves the comment lying. Test it by imagining the other candidate values in that slot: if the comment has to change for any of them, it named the pick rather than the purpose.
- Name a thing by its role, never by an inventory of what it does today.
  - A name listing contents (`theme-bold-headings`) goes stale with every change that widens them, where a name stating what the thing is (`theme-custom`, a fork of its upstream) survives them and leaves the specifics to the comment beside it.
  - A category over the contents is still an inventory, failing one of two ways: a new member doesn't fit it (`display-options`, until a non-visual entry joins), or every item already fits it, members and non-members alike (`saved-settings`, in a file where every line is one), so it separates nothing. When a list in the code decides membership, the mechanism name (`skip_listed_entries`) is the pick, never one option among categories, since the list takes any member.
  - Treat a second rename for the same reason as the signal: the name is chasing the contents, so step up to the role instead of widening the list again.
  - Test it by imagining the next likely change: if the name would have to change too, it named the contents.
- A comment carries what the code can't; anything recoverable from the lines below is noise. Cap a comment block at three lines of prose, about 30 words at standard wrap: past that it's explaining the domain rather than the line, so the explanation belongs in a doc or a commit body with the comment pointing there.
  - **Prose is what's capped.** A sample the reader scans rather than reads doesn't count: an example invocation, sample output, a column layout, a diagram. A 30-line before/after block costs a glance where four lines of explanation cost a paragraph's attention.
  - **The word figure is the backstop.** Three 150-character lines clear the line cap while carrying a paragraph, so a block busting 30 words is over however few lines it occupies.
  - **The test:** delete each sentence in turn, then ask whether a reader could recover it from the code below. Recoverable means cut, however well it reads.
  - **What survives:** a constraint invisible locally (why this call skips the flags its neighbor uses), the tradeoff behind a pick, the failure a guard prevents.
  - **What goes:** restating the mechanism the code already spells out, naming the platforms or commands a reader infers from the surrounding branch, the consequence of a consequence.
  - **Exempt:** a file-header or usage block, which documents the file rather than a statement. The cap governs a comment sitting over code.
- Give a function a header comment with one example call per behavior whenever its name doesn't tell a reader what each kind of arguments does (an argument-count dispatcher, an alias overloaded across unrelated jobs). Lead with what it does, then the examples.
  - Write it on the first draft, even when the sibling you copied the shape from carries none: an uncommented neighbor is no exemption, per "touched code self-heals."
- Build multi-line strings so the source mirrors the rendered output: one statement per output line, each carrying a literal newline, not several `\n` escapes packed into one long line. The split makes the rendered shape visible in the source and keeps diffs line-addressable. A `\n` mid-string is still fine (a header's trailing `\n\n` stays inline). Per-language idioms live in the matching style guide.
- Name a value before using it whenever computing it takes more than one line or the expression doesn't say what it means: bind it to a variable (or predicate function) named for its role, then pass, interpolate or test the name, so the line using it reads as prose. Rendered example (shell): `latest_commit="$(git log ...)"` on its own lines, then `echo "Using ${latest_commit}"`, never a multi-line `$( ... )` opened inside the quotes. An opaque one-liner gets a predicate: `if is_detached_head; then`, not `if [[ "$(git rev-parse --abbrev-ref HEAD)" == HEAD ]]; then`. Clear one-line nesting (`print(len(items))`) stays inline.
- Wrap a name or value set inside a message a person reads (an error, a log line, a prompt) in double quotes, never single: `refusing to push to "public"`, not `refusing to push to 'public'`. Escape the quotes or pick the string delimiter that lets them sit bare.
- End every line of a multi-line sequence the same way, so adding, removing or moving one line touches only that line: a trailing comma after the last list item or argument, a closing `+ ""` (or the language's no-op) after the last piece of a string concatenation. Rendered example:

  ```js
  htmlBody =
    "<p>first</p>" +
    "<p>second</p>" +
    "";
  ```
- Write a config-file list (TOML, YAML) one item per line, even a single item: the opening bracket ends the key's line, each item takes its own line with a trailing comma where the format allows one, and the closing bracket sits alone. Each item then diffs on its own line and adding one touches one line, the same reason a command's flags split one per line. A comment explaining an item goes inside the list, flush above that item, never above the key, so a second item can't strand it. Rendered example:

  ```
  extend-select = [
      # Require type annotations on every function; ty checks only what is annotated.
      "ANN",
  ]
  ```
- Separate config-list entries that run several lines each (a YAML mapping block, a TOML `[[table]]`) with one blank line, including when the second entry joins a lone first one. Keep the first entry flush under its key; one-line entries stay packed. Rendered example:

  ```yaml
  updates:
    - package-ecosystem: "npm"
      directory: "/web/"

    - package-ecosystem: "pip"
      directory: "/"
  ```
- Write a function's parameters one per line with a trailing comma once it takes two or more (`self` counts): the opening paren ends the signature's first line, each parameter takes its own line and the closing paren sits alone before the return type. Adding or removing a parameter then diffs as one line instead of rewriting the signature. A function with one parameter or none stays on one line (`def close(self) -> None:`). Rendered example:

  ```python
  def render(
      theme: str,
      width: int,
  ) -> None:
  ```
- Write a key-value literal in code (a Python `dict`, a JavaScript object, a map) one entry per line with a trailing comma once it holds two or more entries, even when it fits the line limit. Explode any collection literal (a list, a tuple, an array) the same way once it nests another collection literal. Count each literal on its own: one holding a single plain value stays on one line (`{"id": "foo"}`, `[item]`). Rendered example:

  ```python
  settings = {
      "theme": "dark",
      "panels": [
          {"id": "foo"},
      ],
  }
  ```
- Pretty-print every JSON sample in markdown, even a two-key object: two-space indent, one key per line, keys in code-point order (`jq --sort-keys`), so adding a key diffs as one line. Rendered example:

  ```json
  {
    "bar": "baz",
    "foo": false
  }
  ```
