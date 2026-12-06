---
name: trust-audit
description: Re-run the trust-pyramid audit of the Claude Code setup over only what changed since the last run, ranking each new or edited prose rule (CLAUDE.md, supplementals, context docs, style guides, skills, memories) by whether a hook, lint, test, script or config entry could check it instead. Writes the table to a file, flags memories that duplicate a doc or came from a finished thread as prune candidates, then asks which items to build. TRIGGER when the user invokes `/trust-audit` or asks to re-audit, refresh or diff the trust audit. SKIP when the user wants a single memory promoted (that is `codify`) or asks about one rule.
---

# Trust audit

Trust a check over a sentence: a rule a machine can verify belongs in a hook, lint, test, script or config entry, and the prose behind it goes once the check lands. Judgment and tone stay prose. This skill repeats the audit over only what moved since its last run, so each pass costs the size of the diff rather than the size of the setup.

## Ground rules

- Change nothing until the user picks an item, and show every change before it lands.
- Back up `~/.claude/settings.json` (and `settings.local.json`) into the session tmp dir before editing either.
- Never post anything anywhere; a team-repo idea becomes a PR proposal, never a PR.
- Keep the audit to personal config.

## State

The last run lives in `~/.local/state/claude-trust-audit/last_run.json`:

```json
{
  "dot_star_commit": "abcdef123456",
  "memory_mtimes": {
    "<project-slug>/memory/feedback_foo.md": 1234567890
  },
  "personal_context_commit": "1234567",
  "ran_at": "2026-01-01T00:00:00-05:00",
  "table": "/tmp/claude/<session_id>/<NN>-<n>_trust_audit.md"
}
```

- `dot_star_commit` is `git -C ~/.dot-star rev-parse HEAD` at the end of the run.
- `personal_context_commit` is HEAD of the repo the `ai/contexts/private-*` symlinks resolve into (`readlink -f` one, then `git -C <dir> rev-parse HEAD`).
- `memory_mtimes` maps each file under `~/.claude/projects/*/memory/` to its modification time.
- A missing state file means a first run: audit everything.

## Steps

1. **Collect the delta.**
   1. Run `git -C ~/.dot-star diff --stat <dot_star_commit>..HEAD -- ai/ CLAUDE.md` and the same in the personal context repo; read each changed instruction doc, style guide, skill and hook in full.
   2. List memory files that are new, deleted or carry a newer mtime than the state recorded.
   3. Read `~/.claude/settings.json` hooks and permissions whenever the diff touched it.
   4. Say so and stop when nothing changed.
2. **Classify each changed rule.** Give every rule the delta added or reworded a row: the rule, its source `file:line`, the target layer (hook, lint, test, script, config, already enforced, stays prose), what the check would do, feasibility and rank.
   - Grep the hooks dir and the pre-commit configs before calling a rule unenforced; quote the `file:line` that enforces it when one does.
   - Keep judgment and tone rules as prose.
   - Re-rank against the previous table's open rows, so a new rule lands in one list with the old ones.
3. **Flag prune candidates.** Mark each changed memory that duplicates a CLAUDE.md line, context doc, style guide or skill (a `Codified:` line is the strongest tell), or that came from one finished project or thread.
   - Check what reads the memories before proposing a delete: a hook that uses them as a corpus (the real-wording example guard) loses coverage with each file removed, so propose an archive folder it still reads.
4. **Write the table** to the session tmp dir as the next review round (`<NN>-<n>_trust_audit.md`), with the same sections as the last table: build candidates ranked, already enforced, stays prose, prune candidates, conflicts found.
5. **Ask which items to build**, by rank number, and which replay corpus to use. Transcripts older than `cleanupPeriodDays` are gone; the permission log (`~/.claude/permission-requests*.jsonl`) and `history.jsonl` are the fallbacks.
6. **Record the run** by writing the state file, only once the table is written.

## Building a pick

- Put decision logic in a pure module with tests and keep the hook script a thin wrapper.
- Answer `ask` rather than `deny` for anything that posts to other people.
- Treat heredoc text and quoted strings as data, never as commands.
- Replay the transcripts (`~/.claude/projects/*/*.jsonl`) through each hook before enabling it, show what it would have flagged and fix the false alarms first.
- Propose removing the memories each landed check replaces.
- Run `/code-review` on the change, fix what the user picks and re-run the replay.
