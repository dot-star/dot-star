#



##



-
-





##



##





##

-
  -
  -
-
  -
  - Checking only added lines lets a rule land without rewriting the code that predates it; touched code ratchets into compliance as edits come through. Once a rule's backlog is cleared it checks every line, so a hit can't sit unseen in a file nobody edits.
  -
  - A test that writes to the real repo's config instead of its scratch repo leaves every later session committing as the test.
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
- A suite's scratch `git -C <dir> init` follows an inherited `GIT_DIR` to the real repo and can flip it to bare, which breaks every command in the main checkout.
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
