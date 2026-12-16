#



##



-
- The repo copy can't be named `CLAUDE.md`: Claude Code loads any `CLAUDE.md` it finds beside a file it reads as nested memory, so every read under `ai/files/Users/user/.claude/` would load the global memory a second time. `~/.claude/CLAUDE.md` keeps the name Claude Code looks for.





##



##





##

-
  -
  -
-
  -
  - Checking every line keeps a hit from sitting unseen in a file nobody edits, and needs no staged diff or commit range, so CI and a manual `--all-files` run check the same thing a commit does. Clearing a new rule's backlog first keeps turning it on from blocking unrelated commits.
  - A test that writes to the real repo's config instead of its scratch repo leaves every later session committing as the test.
  -
  -
  -
  -
  -
  -
  -
  - One entry replaces an entry per suite, which every new suite had to remember to add; about half never got one. A changed file selects a suite when it sits in the suite's folder named for its subject, or when the suite or its subject names it (its file name, or a Python module's bare name), which picks up shared includes and imports in any folder.
  - Matching the wrapper in `files:` makes a wrapper edit rerun every suite it runs; without it, a wrapper change that breaks a suite passes every commit and only fails in CI.
  -
  -
- A suite's scratch `git -C <dir> init` follows an inherited `GIT_DIR` to the real repo and can flip it to bare, which breaks every command in the main checkout. A suite that leans on the machine's global identity passes locally and fails on the runner, which has none. A suite that reads the machine's own dotfiles (`~/.dot-star`, `~/.claude`) fails the same way, since the runner has neither.
-
-
-

##

###





-
-
-
-

###





-
-
-

###



##

-
- The answer is one letter, so a required Enter is a second keystroke that carries nothing. The rule names the behavior, not a helper, so any single-key read satisfies it.
-
-
- Bash has neither kind, so a name that works when tested in bash can still break every zsh user.
  -
  - `typeset +r` in zsh lists every read-only parameter; only these two are lowercase, the case a local variable name normally takes.
