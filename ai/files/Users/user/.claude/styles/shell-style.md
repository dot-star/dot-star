# Shell style

Conventions for hand-written shell (bash, zsh) that go beyond what `shfmt` enforces.

## Blank lines around `if` blocks

Blank lines around `if` blocks track logical grouping. Keep an assignment flush with the `if` that consumes its result (`x="$(...)"` immediately above `if [[ -z "${x}" ]]; then`); same for consecutive assignments feeding the same conditional. Insert a blank line above standalone `if`s not fed by the previous line, after a closing `fi`, and after the function's `local` declaration block. A line-doc comment describing the `if` stays flush with it, so the blank line goes above the comment.

## Multi-flag invocations

Split a command carrying two or more flags one flag per line. Leave a trailing `\` on each continued line, indent the flags one level under the command, and give any positional argument its own line at the end.

Why: each flag diffs on its own line, so adding, removing, or retuning one flag touches one source line (same reasoning as the pipeline rule below).

```
curl \
    --fail \
    --silent \
    "${url}"
```

Not (every flag packed onto one line):

```
curl --fail --silent "${url}"
```

A single-flag command stays on one line. The rule covers commands landing in a committed file (script, CI `run:` block, Makefile, doc example), not one-off invocations typed at a terminal.

## Quoted string arguments

Quote every literal string a command takes, whether a positional word (a subcommand, a mode), a flag's value or the value half of a `key=value` pair, even when it parses fine bare. Leave the command name itself and a number bare.

```
deploy.sh "rollback"
```

```
deploy \
    --context stage="dev" \
    --region="east" \
    --retries 3
```

Not (string arguments left bare):

```
deploy.sh rollback
```

```
deploy \
    --context stage=dev \
    --region=east \
    --retries 3
```

The rule covers commands landing in a committed file (script, CI `run:` block, Makefile, doc example), not one-off invocations typed at a terminal.

## Quoted glob literals

Quote the literal part of a glob pattern (a `[[ == ]]` test, a `case` arm) and leave only the wildcards bare.

```
[[ "${file}" == *".meta.md" ]]
```

Not (the literal left bare):

```
[[ "${file}" == *.meta.md ]]
```

## Multi-line strings

Build a multi-line string so its source mirrors the rendered output: one append per output line, each carrying a literal `\n`, rather than packing every `\n` into a single `$'...'`.

Why: the source reads line-for-line like what the user sees and a change to one output line touches one source line (clean diffs).

```
reason=$'Heading:\n\n'
reason+=$'\n┌─ first body line'
reason+=$'\n│ second body line'
reason+=$'\n└─ footer'
```

Not (the whole block collapsed onto one source line):

```
reason=$'Heading:\n\n\n┌─ first body line\n│ second body line\n└─ footer'
```

A `\n` mid-string is still fine (a header's trailing `\n\n` stays inline); the rule is about not flattening a multi-line block onto one source line.

## One declaration per `local`

Declare one variable per `local`; give each its own line rather than packing several onto one, whether they carry assignments (`local x=.. y=..`) or are bare names (`local x y z`).

Why: each variable diffs on its own line, so adding, removing, or renaming one touches one source line (same reasoning as the multi-flag rule above).

```
local dir="$1"
local project_root="$2"
```

```
local foo
local bar
local baz
```

Not:

```
local dir="$1" project_root="$2"
```

```
local foo bar baz
```

## Pipelines

Break multi-stage pipelines across lines. Leave `|` at the end of the upstream line and put each downstream stage on its own line, indented one level under the start of the pipeline.

Why: each stage of a pipeline does a distinct thing; one-stage-per-line makes the transform visible and diffs cleaner when stages are added, removed, or reordered.

```
git diff --cached --color=always |
    truncate_long
```

```
git log --pretty=format:'%h %s' |
    grep --invert-match Merge |
    head --lines=20
```

Single-stage commands stay on one line; this only kicks in once a `|` is involved.

## One `jq` call per JSON input

Pull every field a script needs from one JSON input with a single `jq` call, never one call per field.

```
{
    IFS= read -r -d '' prompt
    IFS= read -r -d '' session_id
} < <(
    command jq \
        --raw-output0 \
        '.prompt // "", .session_id // ""'
)
```

Not (one `jq` per field):

```
input=$(cat)
prompt=$(command jq --raw-output '.prompt // empty' <<<"${input}")
session_id=$(command jq --raw-output '.session_id // empty' <<<"${input}")
```

- Split on NUL (`--raw-output0` feeding `read -d ''`) so a multi-line value survives; `@tsv` feeding `read` fits only fields that can never hold a tab or newline.
- Default each field with `// ""`, never `// empty`: `empty` drops the field from the output, so every later `read` lands on the wrong variable.
- Fold a chain (`jq '.a' | jq '.b'`) into one filter too (`jq '.a | .b'`).

## Self-documenting command variables

Shell mechanics for the naming rule in `~/.dot-star/ai/contexts/code-style.md` (name a multi-line or opaque value before using it).

- `local is_valid_json="jq empty"` lets the conditional read `if $is_valid_json "${file}"; then`.
- Prefer the prose-reading predicate even when it costs a small helper function: the "never single-line `if`" rule governs `if` bodies only and never argues against defining such a helper (give it a normal multi-line body).

## `curl` user agent

Drop the user-agent header on every `curl` a committed script runs: always pass `--user-agent ""`, never leaving curl to send its default `curl/<version>` header or a name of the script's own.

```
curl \
    --fail \
    --silent \
    --user-agent "" \
    "${url}"
```

- Never pass a project or script name; the `shell-curl-user-agent` check rejects any value but `""`.
