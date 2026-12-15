# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Claude Code config lives in the user-global slot only

There are two `CLAUDE.md` files in this repo with different scopes:

- `./CLAUDE.md` (this file) is the project guide for working *on* dot-star itself.
- `ai/files/Users/user/.claude/CLAUDE.md` is the user-global memory that ships with this repo and applies when *using* dot-star (and anywhere else Claude runs on this machine).

There is no project-scoped `.claude/settings.json` here on purpose (`.claude/` is gitignored). The user's global config at `~/.claude/settings.json` is itself a symlink into this repo at `ai/files/Users/user/.claude/settings.json` (set up by `script/install.sh`), so editing that file is how you change Claude Code behavior, both inside this checkout and everywhere else on the machine.

`script/install.sh` also symlinks the parent dirs `ai/files/Users/user/.claude/skills`, `commands`, `hooks` and `styles` into `~/.claude/`, so new files under any of them are picked up automatically after install. To alias a slash command, symlink the new name to the existing one (e.g. `cm.md -> commit.md`); the same trick works for skills and hooks.

## Objective

Make everyday CLI work faster and safer. Aliases collapse common git operations (`cm`, `add`, `co`, `push`, `s` = `git status`, `d` = `git diff`) and wrap dangerous defaults like `rm *`. Many are context-sensitive: `s` and `d` dispatch on argument count and whether the cwd is a git repo (see `tools/bash/.aliases.sh` `conditional_s` / `conditional_d`).

## What this repo is

`dot-star` is a dotfiles / shell-environment project. It installs itself by symlinking the working tree to `~/.dot-star` and wiring `~/.bashrc` (and the zsh equivalent) to source a single bootstrap, which in turn sources every `tools/*/.aliases.sh` (and a few other named scripts) from this repo.

Compatibility targets: macOS and Ubuntu (`script/post_install.sh` branches on `$OSTYPE`).

## Commands

- Install / update: `./install.sh`.
  - `./update.sh` is a symlink to the same script and detects the invocation name to run `script/update.sh` (`git pull`, plus `brew upgrade` on macOS) instead of the install.
  - Inside an installed shell, the alias `dotstar` changes into `~/.dot-star`, where `./update.sh` runs the update.
- Lint (matches CI in `.github/workflows/lint.yml`): `pre-commit run --all-files`. The hooks (see `.pre-commit-config.yaml`):
  - `bat` aliases test suite (`tools/bat/.aliases_pretty_print_test.sh`)
  - `black` over Python
  - `block_trimmed_background_output` hook test suite
  - style rule checks (`script/check_style_rules.py`): style rules no formatter covers, plus their test suite; every rule checks every line, so clear a new rule's backlog before adding it
  - `check_bracket_prefix` hook test suite
  - commit identity test suite (`tools/version_control/check_commit_identity_is_real_test.sh`); the check itself blocks a test identity (`test` in the name, an `example.com` email) in every repo through the global `pre-commit` hook `script/post_install.sh` sets
  - doc pointers check (`script/check_doc_pointers_resolve.sh`): every on-demand doc a tracked markdown file points at exists
  - `git` aliases test suites (`tools/version_control/.aliases_*_test.sh`)
  - `git` background rebase of listed repos test suite (`tools/version_control/.rebase_listed_repos_in_background_test.sh`)
  - install check test suite (`tools/bash/.install_check_test.sh`)
  - `load_claude_md_supplementals_on_prompt` hook test suite
  - `pyright` for the one rule `ty` lacks: reject bare generics (`dict`, `list`) that strict Pylance flags
  - `remind_style_guide` hook test suite
  - `remind_when_personal_context_edited_to_bank_it` hook test suite
  - `render_word_diff_by_line_pairs` test suite
  - `ruff-check` over Python
  - settings test suite
  - `shfmt` over shell files
  - `terminal_tty` hook test suite
  - test hooks clear git env check (`script/check_test_hooks_clear_git_env.py`): every test suite entry starts with the wrapper below and its `files:` pattern matches the wrapper, plus its test suite
  - `ty` for Python type checking
  - `warn_when_personal_context_untracked` hook test suite
  - `wrap_colored_lines` test suite
  - `zizmor` for GitHub Actions security
- Run every pre-commit test suite entry through `script/run_test_without_outer_git_env.sh`, which clears the `GIT_*` variables a commit hook inherits and hides the machine's own git config, so a suite sees the bare git CI runs.
- Python version: `.python-version` at the repository root is the single source. CI reads it via `actions/setup-python`, and `ty` picks it up through `uv`; `[tool.ty.environment]` in `pyproject.toml` would be overridden by `uv`, so don't set the version there.
- Run the self-contained automated tests, one per script: `find . -name '*_test.sh' -o -name '*_test.py'` lists them, `bash <path>` or `python <path>` runs one.
- Reload the shell environment after editing without re-installing: `source ~/.dot-star/bootstrap/.bash_profile`.

## Architecture

### Single bootstrap, fan-out to per-tool dirs

`bootstrap/.bash_profile` is the spine. It `cd`s to the repo root and explicitly `source`s a curated list of files, in order. The pattern is one directory per tool under `tools/` (`tools/brew/`, `tools/django/`, `tools/docker/`, `git`-via-`tools/version_control/`, `tools/node/`, `tools/php/`, `tools/python/`, `tools/vim/`, `tools/zsh/`, etc.), each containing an `.aliases.sh` that defines functions and aliases for that tool. Cross-cutting bash files live under `tools/bash/`.

Consequences for changes:

- Adding a new tool directory does nothing until you also add a `source "tools/newtool/.aliases.sh"` line to `bootstrap/.bash_profile`. The bootstrap does not glob.
- Some files are bash-only and are guarded with `if [[ -n "${BASH_VERSION}" ]]`; zsh users get a smaller set (notably `tools/bash/.behavior.sh` is skipped). Mirror that guarding when adding shell-specific features.
- Aliases and functions are intentionally short and overlap by design (e.g. `cgc`/`clc`/`clcm`/`cma`/`aic` all alias `claude_git_commit` in `ai/.aliases.sh`). Don't "deduplicate" these without asking; the redundancy is the point.
- `tools/bash/extra.sh` is gitignored and may be a symlink into another repo; treat it as user-local override territory and don't commit content there.

### Install-time side effects live in `script/post_install.sh`

`script/install.sh` only handles symlinks and bootstrap markers; the heavyweight machine setup (brew formulae/casks, `apt-get` packages, global git config, vim color/swap dirs, fzf, ipython profile, macOS `defaults write` tweaks, etc.) is in `script/post_install.sh`. When adding a new dependency, decide whether it belongs as a symlink in `install.sh` or a package install in `post_install.sh`.

`tools/bash/.install_check.sh` re-runs `./install.sh` at shell startup (asking first only when a step needs sudo) when one of those two files (or `script/install_sudo_checks.sh`, which both source) has changed since the last `./install.sh` run:

- Compares the commit stamp at `~/.dot-star-installed-commit` against `git -C ~/.dot-star rev-parse HEAD`.
- Counts a missing stamp as stale, so a host installed before the stamp existed still re-installs.
- Ignores edits elsewhere, which take effect on re-source; anything that genuinely requires a re-install must land in `install.sh` or `post_install.sh` for the signal to fire.

### Bootstrap markers in user rc files

`setup_bootstrap` in `script/install.sh` writes a block bracketed by `# Begin dot-star bootstrap.` / `# End dot-star bootstrap.` into `~/.bash_profile`, `~/.bashrc` and `~/.zshrc`, and the same block with `--` markers into `~/.hammerspoon/init.lua` (from `script/post_install.sh`), removing any prior block first. If you change the bootstrap snippet, an existing user only picks it up by re-running `./install.sh`. Don't hand-edit those files in CI or scripts; round-trip through `setup_bootstrap`.

## Project conventions

- Shell style: prefer explicit `if` blocks over `&&`/`||` one-liners in functions; the `style-rules-shell` pre-commit hook enforces it (separate from `shfmt`, which only handles indentation).
- Y/n prompts: accept a single keypress; never make the user press Enter after it.
- `set -x`, `set -euo pipefail`, and noisy `echo`s are common and intentional in installer / pruning scripts; keep them when editing those files.
- JSON files: alphabetize keys with `jq --sort-keys` when editing. Skip generated files (lockfiles, build artifacts, snapshots).
- Don't name a shell variable after a zsh special parameter, even under `local`:
  - Tied names (`path`, `fpath`, `manpath`, `cdpath`) mirror `$PATH`/etc., so an assignment silently clobbers the real env var.
  - Read-only names (`status`, `zsh_eval_context`) make the assignment fail, which aborts the calling command.
