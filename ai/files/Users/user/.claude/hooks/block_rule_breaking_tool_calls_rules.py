"""
Decide whether a tool call breaks one of the user's checkable rules, for `block_rule_breaking_tool_calls.py`.

Import-only (no shebang, not executable): pure decision logic with no I/O, so
every rule is testable from a string and a `SessionContext`. The hook reads the
payload and the transcript; this module only judges.

Each rule started as prose in `~/.claude/CLAUDE.md`, a style guide or a memory:

- Commit subjects and PR titles keep the commit-message style (no em dash,
  no trailing period, no type prefix, no Claude trailer, a verb leading).
  A repo whose house style leads with a type prefix opts out of that one
  check through `git config dotstar.commitTypePrefix true`.
- `git add` names its paths; the blanket forms are denied and a path no
  earlier call in this session edited or named gets a prompt.
- A command never leads with `cd`.
- A bare `c` accepting a commit offer runs the `commit` skill, never a raw commit.
- Temporary files land in the session's own dir.
- A push to the `public` remote never sets upstream tracking.
- `gh pr create --head` names a branch that exists locally, so `gh pr view` finds the PR.
- `chmod NNN` is aliased to a mode display in this shell and changes nothing.
"""

import re
from collections.abc import Iterable
from collections.abc import Iterator
from collections.abc import Sequence
from dataclasses import dataclass
from dataclasses import replace
from pathlib import PurePosixPath

from block_rule_breaking_tool_calls_parse import HEREDOC_MARKER_PATTERN
from block_rule_breaking_tool_calls_parse import ParsedCommand
from block_rule_breaking_tool_calls_parse import SimpleCommand
from block_rule_breaking_tool_calls_parse import parse_command
from claude_session_dir import claude_session_dir

# Reject these first words in a subject: each is a valid verb that parses as a noun at a glance.
NOUN_FIRST_LEADERS = frozenset(
    [
        "baseline",
        "brief",
        "file",
        "mark",
        "plant",
        "surface",
    ]
)

# Match a type prefix in any casing (`feat:`, `Fix(scope)!:`); the colon is the tell.
TYPE_PREFIX_PATTERN = re.compile(r"^[A-Za-z]+(\([^)]*\))?!?:\s")

# Match the trailers Claude Code adds unless told not to.
CLAUDE_TRAILER_PATTERNS = (
    re.compile(r"co-authored-by:[^\n]*(claude|anthropic\.com)", re.IGNORECASE),
    re.compile(r"generated with \[?claude code", re.IGNORECASE),
)

# Match the word the user bans from every text a person reads, in each of its forms.
LEAK_PATTERN = re.compile(r"\bleak(s|ed|ing|age|y)?\b", re.IGNORECASE)

# Match a todo-tick subject, the one place `Mark` may lead.
MARK_DONE_PATTERN = re.compile(r"^Mark\b.*\bdone\b")

# Match a heredoc fed through `$(cat <<EOF ... EOF)`, the usual way a multi-line message reaches `-m`.
CAT_HEREDOC_PATTERN = re.compile("^\\$\\(cat\\s+\x00heredoc:(\\d+)\x00\\s*\\)$")

# Match a variable expansion, whose value the hook can't see (`$subject`, `${title}`).
VARIABLE_PATTERN = re.compile(r"\$[A-Za-z_{]")

# Match a `$NAME` or `${NAME}` reference, capturing the name.
VARIABLE_REFERENCE_PATTERN = re.compile(r"\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))")

# Accept these whole prompts as accepting a commit offer.
BARE_COMMIT_REPLIES = frozenset(
    [
        "c",
        "cm",
        "commit",
        "🚢",
    ]
)

# Accept these skill names as the commit skill.
COMMIT_SKILL_NAMES = frozenset(
    [
        "cm",
        "commit",
    ]
)

# Skip these shell keywords ahead of a program (`if true; then git add -A; fi`).
SHELL_KEYWORDS = frozenset(
    [
        "!",
        "do",
        "elif",
        "else",
        "if",
        "then",
        "time",
        "until",
        "while",
        "{",
    ]
)

# Skip these wrappers, which run the program after them, with the options of each that consume the next word.
WRAPPER_OPTIONS_WITH_VALUE: dict[str, frozenset[str]] = {
    "builtin": frozenset(),
    "command": frozenset(),
    "env": frozenset(["-C", "-S", "-u", "--chdir", "--split-string", "--unset"]),
    "exec": frozenset(["-a"]),
    "nice": frozenset(["-n", "--adjustment"]),
    "nohup": frozenset(),
    "sudo": frozenset(["-C", "-D", "-g", "-h", "-p", "-R", "-T", "-U", "-u"]),
    "xargs": frozenset(["-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s"]),
}

# Let a leading `cd` through ahead of these, which work only on the cwd and take no path.
CWD_BOUND_COMMANDS = frozenset(
    [
        "promote",
        "wtd",
    ]
)

# Treat these git options as taking a value in the next word, ahead of the subcommand.
GIT_GLOBAL_OPTIONS_WITH_VALUE = frozenset(
    [
        "-C",
        "-c",
        "--exec-path",
        "--git-dir",
        "--namespace",
        "--work-tree",
    ]
)

# Deny these `git add` words, each of which stages paths the command never names.
BLANKET_ADD_WORDS = frozenset(
    [
        "--all",
        "--no-ignore-removal",
        "--update",
        ".",
        "./",
        ":/",
        "*",
    ]
)

# Read these `git add` options as taking the next word as their value.
ADD_OPTIONS_WITH_VALUE = frozenset(
    [
        "--chmod",
    ]
)

# Push options taking the next word as their value, which is never the remote.
PUSH_OPTIONS_WITH_VALUE = frozenset(
    [
        "-o",
        "--exec",
        "--push-option",
        "--receive-pack",
        "--repo",
    ]
)

# `gh` options taking the next word as their value, wherever they sit.
GH_OPTIONS_WITH_VALUE = frozenset(
    [
        "-R",
        "--repo",
    ]
)

# Read these programs' non-option words as files they write, so naming one counts as touching it.
WRITING_PROGRAMS = frozenset(
    [
        "chmod",
        "cp",
        "ln",
        "mv",
        "rm",
        "tee",
        "touch",
    ]
)

# Count these programs as putting content into every file they write (`sed` and `perl` only in place).
CONTENT_WRITING_PROGRAMS = frozenset(
    [
        "perl",
        "sed",
        "tee",
    ]
)

# Count these programs as putting content into the last file they name.
COPYING_PROGRAMS = frozenset(
    [
        "cp",
        "mv",
    ]
)

# Read these git subcommands' non-option words as files they write.
WRITING_GIT_SUBCOMMANDS = frozenset(
    [
        "checkout",
        "mv",
        "restore",
        "rm",
    ]
)

# Read the word after each of these as a branch the git subcommand creates.
BRANCH_CREATING_OPTIONS: dict[str, tuple[str, ...]] = {
    "checkout": ("-b", "-B"),
    "switch": ("-c", "-C", "--create", "--force-create"),
}

# Count these as renaming a branch; any other `git branch` option lists, deletes or configures.
BRANCH_RENAMING_OPTIONS = frozenset(
    [
        "-M",
        "-m",
        "--move",
    ]
)

# Read a script these interpreters run inline (`-c`, `-e` or a heredoc on stdin) for the files it writes.
SCRIPT_INTERPRETERS = frozenset(
    [
        "node",
        "perl",
        "python",
        "python3",
        "ruby",
    ]
)

# Count an inline script as writing only when it calls one of these, so a script that only reads never vouches for a path.
SCRIPT_WRITE_CALLS = (
    ".write(",
    "os.rename(",
    "os.replace(",
    "shutil.copy",
    "shutil.move(",
    "write_bytes(",
    "write_text(",
    "writeFile(",
    "writeFileSync(",
)

# Keep quotes, whitespace and brackets out of a path literal, so `'fs').writeFileSync('` never reads as one.
SCRIPT_PATH_CHARACTER = r"""[^'"\s()\[\]{},]"""

# Match a quoted literal in an inline script that reads as a file: a `.` or `/` inside.
SCRIPT_PATH_LITERAL_PATTERN = re.compile(
    rf"""(?P<quote>['"])(?P<path>{SCRIPT_PATH_CHARACTER}*[./]{SCRIPT_PATH_CHARACTER}*)(?P=quote)"""
)

# Match a leading `NAME=value` assignment ahead of the program.
ASSIGNMENT_PATTERN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")

# Treat these as the system temp roots a path can sit under.
TEMP_ROOTS = (
    PurePosixPath("/tmp"),
    PurePosixPath("/private/tmp"),
)

# Match the harness scratchpad root, `/tmp/claude-<uid>/`.
HARNESS_SCRATCHPAD_PATTERN = re.compile(r"^claude-\d+$")


@dataclass(frozen=True)
class Decision:
    """
    Represents a hook verdict with the reason the model reads.

    `deny` and `ask` set a permission decision. `remind` sets none: the call
    goes through the normal permission flow and the reason reaches the model
    as context.
    """

    verdict: str
    reason: str


@dataclass(frozen=True)
class Invocation:
    """Represents the program a simple command runs, past any assignments and wrappers."""

    program: str
    arguments: tuple[str, ...]
    typed_program: str
    wrapped: bool


@dataclass(frozen=True)
class ToolCall:
    """
    One earlier tool call from the transcript.

    :param name: Tool name (e.g. `Bash`, `Edit`).
    :param tool_input: The call's input object.
    :param cwd: Directory the session was in when it made the call.
    """

    name: str
    tool_input: dict[str, object]
    cwd: str


@dataclass(frozen=True)
class SessionContext:
    """Represents what the hook knows about the session around one tool call."""

    cwd: str
    session_id: str
    has_transcript: bool
    touched_paths: frozenset[str]
    handed_over_paths: frozenset[str]
    last_prompt: str | None
    skills_since_prompt: frozenset[str]
    type_prefix_allowed: bool
    local_branches: frozenset[str]
    remote_repos: frozenset[str]


def decide_bash(
    command: str,
    context: SessionContext,
) -> Decision | None:
    """
    Returns the strongest verdict any rule reaches for a Bash command.

    A deny outranks an ask, since a denied command never reaches the prompt.

    :param command: Command as submitted by the Bash tool call.
    :param context: Session state read from the payload and transcript.
    :return: The verdict, or None to fall through to the normal permission flow.
    """
    parsed = parse_command(command=command)
    if parsed is None:
        return None

    decisions: list[Decision] = []
    leading_cd = check_leading_cd(parsed=parsed)
    if leading_cd is not None:
        decisions.append(leading_cd)

    # Count a file an earlier command in this same chain writes (`mv new "$F" && git add "$F"`) as touched.
    written: set[str] = set()

    # Count a branch an earlier command in this same chain creates as local.
    local_branches = context.local_branches
    for expanded, directory in walk_commands(parsed=parsed, cwd=context.cwd):
        chain_context = replace(
            context,
            touched_paths=context.touched_paths | written,
            local_branches=local_branches,
        )
        decisions.extend(
            check_simple_command(simple=expanded, parsed=parsed, context=chain_context, directory=directory)
        )
        written.update(paths_written_by_simple(simple=expanded, parsed=parsed, directory=directory))
        branch = branch_made_by(simple=expanded)

        # Leave an empty set empty: it marks a checkout the hook never read.
        if branch is not None and local_branches:
            local_branches = local_branches | {branch}

    return strongest(decisions=decisions)


def walk_commands(
    parsed: ParsedCommand,
    cwd: str,
) -> Iterator[tuple[SimpleCommand, PurePosixPath | None]]:
    """
    Yields each simple command with chain variables expanded, beside the directory it runs in.

    Follows `cd` and literal `NAME=value` assignments through the chain, keeping one
    frame per subshell depth so a `cd` inside `( ... )` ends with it.

    :param parsed: Whole parsed command.
    :param cwd: Directory the command line starts in.
    :return: Pairs of (expanded simple command, directory or None when unknown).
    """
    frames: list[tuple[PurePosixPath | None, dict[str, str]]] = [(PurePosixPath(cwd), {})]
    for simple in parsed.commands:
        while len(frames) <= simple.subshell_depth:
            directory, variables = frames[-1]
            frames.append((directory, dict(variables)))

        del frames[simple.subshell_depth + 1 :]
        directory, variables = frames[-1]
        expanded = expand_variables(simple=simple, variables=variables)
        yield expanded, directory
        frames[-1] = (
            directory_after(simple=expanded, directory=directory),
            {**variables, **assigned_variables(simple=expanded)},
        )


def assigned_variables(simple: SimpleCommand) -> dict[str, str]:
    """
    Returns the variables a bare assignment command sets, when their values are literal.

    :param simple: Simple command (e.g. `T=/tmp/claude/1234567/repo`).
    :return: Name to value, empty unless the command only assigns.
    """
    if split_program(simple=simple) is not None:
        return {}

    variables: dict[str, str] = {}
    for raw_word, word in zip(simple.raw_words, simple.words, strict=True):
        if not ASSIGNMENT_PATTERN.match(raw_word):
            continue

        name, value = word.split("=", 1)
        if is_literal_path(word=value) or value == "":
            variables[name] = value

    return variables


def expand_variables(
    simple: SimpleCommand,
    variables: dict[str, str],
) -> SimpleCommand:
    """
    Returns the command with `$NAME` and `${NAME}` swapped for values assigned earlier in the chain.

    A variable the chain never assigned stays as typed, so rules still see it as unresolvable.

    :param simple: Simple command as parsed.
    :param variables: Literal values assigned by earlier commands in the chain.
    :return: The command with known variables expanded in its words and redirect targets.
    """
    if not variables:
        return simple

    return replace(
        simple,
        words=tuple(expand_word(word=word, variables=variables) for word in simple.words),
        redirects=tuple(
            replace(redirect, target=expand_word(word=redirect.target, variables=variables))
            for redirect in simple.redirects
        ),
    )


def expand_word(
    word: str,
    variables: dict[str, str],
) -> str:
    """
    Returns a word with each known variable reference replaced by its value.

    :param word: Word as parsed (e.g. `$T/repo`).
    :param variables: Literal values assigned earlier in the chain.
    :return: The expanded word; unknown references stay as typed.
    """
    return VARIABLE_REFERENCE_PATTERN.sub(
        lambda match: variables.get(match.group(1) or match.group(2), match.group(0)),
        word,
    )


def directory_after(
    simple: SimpleCommand,
    directory: PurePosixPath | None,
) -> PurePosixPath | None:
    """
    Returns the directory the next command in a chain runs in, following a `cd`.

    :param simple: Simple command that just ran.
    :param directory: Directory it ran in, or None when unknown.
    :return: The next command's directory, or None once a `cd` goes somewhere
        the hook can't resolve (a variable, `~`, `-`).
    """
    invocation = split_program(simple=simple)
    if invocation is None or invocation.program not in ("cd", "pushd"):
        return directory
    elif len(invocation.arguments) != 1 or not is_literal_path(word=invocation.arguments[0]):
        return None
    elif invocation.arguments[0].startswith("/"):
        return PurePosixPath(normalize(path=invocation.arguments[0]))
    elif directory is None:
        return None
    else:
        return PurePosixPath(normalize(path=directory / invocation.arguments[0]))


def is_literal_path(word: str) -> bool:
    """
    Returns whether a word names a path without anything the shell would still expand.

    :param word: Word as parsed (quotes already removed).
    :return: False for a variable, substitution, `~` or `-`.
    """
    names_shell_shorthand = word in ("", "-") or word.startswith("~")
    holds_expansion = "$" in word or "`" in word or HEREDOC_MARKER_PATTERN.search(word) is not None
    return not names_shell_shorthand and not holds_expansion


def decide_file_write(
    file_path: str,
    context: SessionContext,
) -> Decision | None:
    """
    Returns a deny when a Write or Edit targets a temp path outside the session's dirs.

    :param file_path: Absolute path the tool call writes (e.g. `/tmp/notes.md`).
    :param context: Session state read from the payload.
    :return: The verdict, or None when the path is fine.
    """
    if is_stray_temp_path(path=file_path, context=context):
        return Decision(verdict="deny", reason=stray_temp_reason(path=file_path, context=context))
    else:
        return None


def strongest(decisions: Sequence[Decision]) -> Decision | None:
    """
    Returns the first deny, else the first ask, else the first reminder, joining every reason of that verdict.

    :param decisions: Verdicts the rules reached, in command order.
    :return: One combined verdict, or None when no rule fired.
    """
    for verdict in ("deny", "ask", "remind"):
        reasons = [decision.reason for decision in decisions if decision.verdict == verdict]
        if reasons:
            return Decision(verdict=verdict, reason="\n\n".join(reasons))

    return None


def check_simple_command(
    simple: SimpleCommand,
    parsed: ParsedCommand,
    context: SessionContext,
    directory: PurePosixPath | None,
) -> list[Decision]:
    """
    Returns every verdict the per-command rules reach for one simple command.

    :param simple: Simple command to judge.
    :param parsed: Whole parsed command, for heredoc bodies.
    :param context: Session state.
    :param directory: Directory the command runs in, after any earlier `cd` in
        the chain, or None when unknown.
    :return: Verdicts reached, possibly empty.
    """
    decisions: list[Decision] = []
    decisions.extend(check_redirects(simple=simple, context=context))

    invocation = split_program(simple=simple)
    if invocation is None:
        return decisions

    # Check only a bare `chmod`: `\chmod` and `command chmod` already skip the alias.
    if invocation.program == "chmod" and invocation.typed_program == "chmod" and not invocation.wrapped:
        decisions.extend(check_chmod(arguments=invocation.arguments))
    elif invocation.program == "tee":
        decisions.extend(check_tee(arguments=invocation.arguments, context=context))
    elif invocation.program == "git":
        decisions.extend(
            check_git(
                arguments=invocation.arguments,
                simple=simple,
                parsed=parsed,
                context=context,
                directory=directory,
            )
        )
    elif invocation.program == "gh":
        decisions.extend(check_gh(arguments=invocation.arguments, simple=simple, parsed=parsed, context=context))
        decisions.extend(check_pr_head(arguments=invocation.arguments, context=context, directory=directory))

    return decisions


def split_program(simple: SimpleCommand) -> Invocation | None:
    """
    Returns the program a simple command runs and its arguments.

    Skips leading `NAME=value` assignments, shell keywords (`then`, `do`, `!`)
    and wrappers that run another program (`command`, `env`, `sudo`, `xargs`),
    so `then FOO=1 sudo git add -A` still reads as `git`.

    :param simple: Simple command to read.
    :return: The invocation, or None when the command holds no program (only
        assignments, keywords or a bare wrapper).
    """
    index = 0
    wrapped = False
    while index < len(simple.words):
        word = simple.words[index]
        if ASSIGNMENT_PATTERN.match(simple.raw_words[index]) or word in SHELL_KEYWORDS:
            index += 1
        elif word in WRAPPER_OPTIONS_WITH_VALUE:
            wrapped = True
            index = skip_wrapper_options(
                words=simple.words,
                index=index + 1,
                options_with_value=WRAPPER_OPTIONS_WITH_VALUE[word],
            )
        else:
            break

    if index >= len(simple.words):
        return None
    else:
        return Invocation(
            program=simple.words[index],
            arguments=simple.words[index + 1 :],
            typed_program=simple.raw_words[index],
            wrapped=wrapped,
        )


def skip_wrapper_options(
    words: Sequence[str],
    index: int,
    options_with_value: frozenset[str],
) -> int:
    """
    Returns the index of the first word past a wrapper's own options and assignments.

    :param words: Words of the simple command.
    :param index: Index just past the wrapper word (e.g. past `sudo`).
    :param options_with_value: The wrapper's options that consume the next word (e.g. `-u` for `sudo`).
    :return: Index of the wrapped program.
    """
    while index < len(words):
        word = words[index]
        if word == "--":
            return index + 1
        elif word in options_with_value:
            index += 2
        elif (word.startswith("-") and len(word) > 1) or ASSIGNMENT_PATTERN.match(word):
            index += 1
        else:
            return index

    return index


def check_leading_cd(parsed: ParsedCommand) -> Decision | None:
    """
    Returns a reminder when the command line's first simple command is a `cd` or `pushd`.

    A reminder rather than a deny: a leading `cd` costs a permission prompt,
    not correctness, so the command runs and the habit gets nudged.

    :param parsed: Whole parsed command.
    :return: The reminder, or None.
    """
    if not parsed.commands:
        return None

    invocation = split_program(simple=parsed.commands[0])
    if invocation is None:
        return None
    elif invocation.program in ("cd", "pushd") and not runs_cwd_bound_command(parsed=parsed):
        return Decision(
            verdict="remind",
            reason=(
                f"This command led with `{invocation.program}`. A leading `cd` drags an otherwise allowlisted "
                "chain into a permission prompt; the user's preference is to run from the current directory "
                "and pass the other directory as an absolute path (`git -C`, `env --chdir`, or the tool's own flag)."
            ),
        )
    else:
        return None


def runs_cwd_bound_command(parsed: ParsedCommand) -> bool:
    """
    Returns whether the command after a leading `cd` is one that only works on the cwd.

    :param parsed: Whole parsed command, led by a `cd`.
    :return: True when the second command is in `CWD_BOUND_COMMANDS` (e.g. `wtd`), which
        has no path argument for the `cd` to fold into.
    """
    if len(parsed.commands) < 2:
        return False

    invocation = split_program(simple=parsed.commands[1])
    return invocation is not None and invocation.program in CWD_BOUND_COMMANDS


def check_chmod(arguments: Sequence[str]) -> list[Decision]:
    """
    Returns a deny for a `chmod` the shell's alias would swallow.

    The `chmod` alias runs the real command only when an argument starts with
    `-` or `+`; anything else (`600`, `u+x`) prints mode bits and changes nothing.

    :param arguments: Words after `chmod`.
    :return: A deny, or nothing when the alias passes the call through.
    """
    for argument in arguments:
        if argument.startswith(("-", "+")):
            return []

    return [
        Decision(
            verdict="deny",
            reason=(
                "`chmod` is aliased in this shell: without a `-` or `+` argument it only prints mode bits "
                "and changes nothing. Use `\\chmod <mode> <file>` (or `git update-index --chmod=+x <path>` "
                "to fix only the staged mode)."
            ),
        )
    ]


def check_git(
    arguments: Sequence[str],
    simple: SimpleCommand,
    parsed: ParsedCommand,
    context: SessionContext,
    directory: PurePosixPath | None,
) -> list[Decision]:
    """
    Returns the verdicts the git rules reach for one `git` invocation.

    :param arguments: Words after `git`.
    :param simple: Simple command, for its heredocs.
    :param parsed: Whole parsed command, for heredoc bodies.
    :param context: Session state.
    :param directory: Directory the command runs in, or None when unknown.
    :return: Verdicts reached, possibly empty.
    """
    subcommand, sub_arguments, dash_c = split_git_subcommand(arguments=arguments)
    base = resolve_directory(dash_c=dash_c, directory=directory)

    if subcommand in ("add", "stage"):
        return check_git_add(arguments=sub_arguments, base=base, context=context)
    elif subcommand == "commit":
        return check_git_commit(arguments=sub_arguments, simple=simple, parsed=parsed, context=context)
    elif subcommand == "push":
        return check_git_push(arguments=sub_arguments)
    elif subcommand == "branch":
        return check_git_branch(arguments=sub_arguments)
    else:
        return []


def split_git_subcommand(arguments: Sequence[str]) -> tuple[str | None, list[str], str | None]:
    """
    Returns the git subcommand, its arguments and the `-C` directory, skipping global options.

    :param arguments: Words after `git` (e.g. `-C`, `repo`, `add`, `file`).
    :return: Subcommand (None when there is none), its arguments, and the last `-C` value.
    """
    directory: str | None = None
    index = 0
    while index < len(arguments):
        word = arguments[index]
        if word in GIT_GLOBAL_OPTIONS_WITH_VALUE:
            if word == "-C" and index + 1 < len(arguments):
                directory = arguments[index + 1]
            index += 2
        elif word.startswith("-"):
            index += 1
        else:
            return word, list(arguments[index + 1 :]), directory

    return None, [], directory


def resolve_directory(
    dash_c: str | None,
    directory: PurePosixPath | None,
) -> PurePosixPath | None:
    """
    Returns the directory a git command works on.

    :param dash_c: The `-C` value, or None when the command has none.
    :param directory: Directory the command runs in, or None when unknown.
    :return: Absolute directory, or None when the hook can't resolve it.
    """
    if dash_c is None:
        return directory
    elif not is_literal_path(word=dash_c):
        return None
    elif dash_c.startswith("/"):
        return PurePosixPath(normalize(path=dash_c))
    elif directory is None:
        return None
    else:
        return PurePosixPath(normalize(path=directory / dash_c))


def check_git_add(
    arguments: Sequence[str],
    base: PurePosixPath | None,
    context: SessionContext,
) -> list[Decision]:
    """
    Returns a deny for a blanket `git add`, else an ask for a path the session neither named nor was handed.

    `-A` and `-u` are blanket only without a pathspec: with one they stage just
    the named paths, deletions included. A scratch repo under a temp root is
    exempt, since nobody else edits it.

    :param arguments: Words after `add`.
    :param base: Directory the command works on, or None when unknown.
    :param context: Session state.
    :return: Verdicts reached, possibly empty.
    """
    if base is not None and is_under_temp_root(path=str(base)):
        return []

    paths: list[str] = []
    if any(word == "--pathspec-from-file" or word.startswith("--pathspec-from-file=") for word in arguments):
        return [blanket_add_deny(word="--pathspec-from-file")]

    sweeping_flag: str | None = None
    after_double_dash = False
    index = 0
    while index < len(arguments):
        word = arguments[index]
        index += 1
        if after_double_dash:
            paths.append(word)
        elif word == "--":
            after_double_dash = True
        elif word in ADD_OPTIONS_WITH_VALUE:
            index += 1
        elif word.startswith("--"):
            if word in BLANKET_ADD_WORDS:
                sweeping_flag = word
        elif word.startswith("-") and len(word) > 1:
            if "A" in word[1:] or "u" in word[1:]:
                sweeping_flag = word
        else:
            paths.append(word)

    for path in paths:
        if path in BLANKET_ADD_WORDS or names_ancestor(path=path, base=base):
            return [blanket_add_deny(word=path)]

    if sweeping_flag is not None and not paths:
        return [blanket_add_deny(word=sweeping_flag)]

    if not context.has_transcript or base is None:
        return []

    untouched = [
        path
        for path in paths
        if is_literal_path(word=path)
        and not was_touched(path=path, base=base, context=context)
        and not was_handed_over(path=path, base=base, context=context)
    ]
    if untouched:
        listed = ", ".join(f"`{path}`" for path in untouched)
        return [
            Decision(
                verdict="ask",
                reason=(
                    f"`git add` names {listed}, which no earlier call in this session edited or named and no "
                    "`ca` prompt handed it. The user edits the same checkout in parallel, so check `git status --porcelain` "
                    "and stage only this session's own paths."
                ),
            )
        ]
    else:
        return []


def names_ancestor(
    path: str,
    base: PurePosixPath | None,
) -> bool:
    """
    Returns whether a pathspec names the directory the command runs in or one above it.

    :param path: Path as `git add` names it (e.g. `..`, `/repo`).
    :param base: Directory the command works on, or None when unknown.
    :return: True when the path stages everything under the cwd, like `.` does.
    """
    if base is None or not is_literal_path(word=path):
        return False

    absolute = normalize(path=base / path)
    base_text = normalize(path=base)
    return base_text == absolute or base_text.startswith(absolute.rstrip("/") + "/")


def blanket_add_deny(word: str) -> Decision:
    """
    Returns the deny for a `git add` form that stages paths it never names.

    :param word: The offending word (e.g. `-A`, `.`).
    :return: The deny.
    """
    return Decision(
        verdict="deny",
        reason=(
            f"`git add {word}` stages paths it never names, which sweeps in the user's parallel edits. "
            "Run `git status --porcelain`, then `git add -- <path> ...` naming only the paths this session edited."
        ),
    )


def was_touched(
    path: str,
    base: PurePosixPath,
    context: SessionContext,
) -> bool:
    """
    Returns whether the session edited a path or named it in an earlier command.

    Only an exact match counts: a directory holding one edited file still holds
    the user's parallel edits, so `git add <dir>` asks.

    :param path: Path as `git add` names it (relative to `base`, or absolute).
    :param base: Directory the command runs in.
    :param context: Session state.
    :return: True when the session has a hand in the path.
    """
    return normalize(path=base / path) in context.touched_paths


def was_handed_over(
    path: str,
    base: PurePosixPath,
    context: SessionContext,
) -> bool:
    """
    Returns whether a path was pending when a `ca` prompt handed the checkout's edits to the session.

    A file the user starts editing after that prompt isn't on the list, so it still asks.

    :param path: Path as `git add` names it (relative to `base`, or absolute).
    :param base: Directory the command runs in.
    :param context: Session state.
    :return: True when the path was handed over.
    """
    return normalize(path=base / path) in context.handed_over_paths


def normalize(path: PurePosixPath | str) -> str:
    """
    Returns a path with `.` and `..` segments folded, without touching the disk.

    :param path: Absolute path (e.g. `/repo/hooks/../CLAUDE.md`).
    :return: The folded path as a string.
    """
    parts: list[str] = []
    for part in PurePosixPath(path).parts[1:]:
        if part == "..":
            if parts:
                parts.pop()
        elif part != ".":
            parts.append(part)

    return "/" + "/".join(parts)


def check_git_commit(
    arguments: Sequence[str],
    simple: SimpleCommand,
    parsed: ParsedCommand,
    context: SessionContext,
) -> list[Decision]:
    """
    Returns the verdicts for a `git commit`: the commit-skill rule, then the message style.

    :param arguments: Words after `commit`.
    :param simple: Simple command, for a heredoc fed to `-F -`.
    :param parsed: Whole parsed command, for heredoc bodies.
    :param context: Session state.
    :return: Verdicts reached, possibly empty.
    """
    decisions: list[Decision] = []
    message = commit_message(arguments=arguments, simple=simple, parsed=parsed)

    if message is not None and skipped_commit_skill(context=context):
        decisions.append(
            Decision(
                verdict="deny",
                reason=(
                    f"The user accepted a commit offer with `{context.last_prompt}`, which asks for the "
                    "`commit` skill: invoke it so the user picks the subject from numbered drafts."
                ),
            )
        )

    if message is not None:
        problems = find_text_problems(
            subject=first_line(text=message),
            text=message,
            type_prefix_allowed=context.type_prefix_allowed,
        )
        if problems:
            decisions.append(text_problems_deny(kind="Commit message", problems=problems))

    return decisions


def skipped_commit_skill(context: SessionContext) -> bool:
    """
    Returns whether a bare commit acceptance is being answered without the commit skill.

    :param context: Session state.
    :return: True when the last prompt is a bare commit reply and no commit skill ran since.
    """
    if context.last_prompt is None:
        return False

    is_bare_commit_reply = context.last_prompt.strip().lower() in BARE_COMMIT_REPLIES
    ran_commit_skill = bool(context.skills_since_prompt & COMMIT_SKILL_NAMES)
    return is_bare_commit_reply and not ran_commit_skill


def commit_message(
    arguments: Sequence[str],
    simple: SimpleCommand,
    parsed: ParsedCommand,
) -> str | None:
    """
    Returns the message a `git commit` sets, joining several `-m` values as paragraphs.

    :param arguments: Words after `commit`.
    :param simple: Simple command, for a heredoc fed to `-F -`.
    :param parsed: Whole parsed command, for heredoc bodies.
    :return: The message, or None when the command sets none or builds it in a way
        the hook can't read (a variable, a file).
    """
    paragraphs: list[str] = []
    index = 0
    while index < len(arguments):
        word = arguments[index]
        index += 1
        value: str | None = None
        if word in ("-m", "--message", "-F", "--file"):
            if index >= len(arguments):
                return None
            value = arguments[index]
            index += 1
            if word in ("-F", "--file"):
                value = file_message(value=value, simple=simple, parsed=parsed)
                if value is None:
                    return None
        elif word == "--trailer":
            if index >= len(arguments):
                return None
            value = arguments[index]
            index += 1
        elif word.startswith("--trailer="):
            value = word.removeprefix("--trailer=")
        elif word.startswith("--message="):
            value = word.removeprefix("--message=")
        elif word.startswith("-m") and len(word) > 2:
            value = word[2:]
        elif word.startswith("-") and not word.startswith("--") and word.endswith("m") and len(word) > 2:
            # Read a clustered `-am` as `-a -m`; `validate_bash_command.sh` already asks about the `-a`.
            if index >= len(arguments):
                return None
            value = arguments[index]
            index += 1

        if value is not None:
            resolved = resolve_word(word=value, parsed=parsed)
            if resolved is None:
                return None
            paragraphs.append(resolved)

    if paragraphs:
        return "\n\n".join(paragraphs)
    else:
        return None


def file_message(
    value: str,
    simple: SimpleCommand,
    parsed: ParsedCommand,
) -> str | None:
    """
    Returns the message `-F` reads when it reads stdin from a heredoc.

    :param value: The `-F` value (e.g. `-`).
    :param simple: Simple command, whose heredoc feeds stdin.
    :param parsed: Whole parsed command, for heredoc bodies.
    :return: The heredoc body, or None for a real file the hook can't see.
    """
    if value == "-" and simple.heredoc_indexes:
        return parsed.heredoc_bodies[simple.heredoc_indexes[-1]]
    else:
        return None


def resolve_word(
    word: str,
    parsed: ParsedCommand,
) -> str | None:
    """
    Returns a word's literal text, reading a `$(cat <<EOF ... EOF)` substitution as its heredoc.

    :param word: Word as parsed.
    :param parsed: Whole parsed command, for heredoc bodies.
    :return: The text, or None when the word holds a substitution or variable the hook can't evaluate.
    """
    match = CAT_HEREDOC_PATTERN.match(word)
    if match is not None:
        return parsed.heredoc_bodies[int(match.group(1))]
    elif "$(" in word or "`" in word or HEREDOC_MARKER_PATTERN.search(word) or VARIABLE_PATTERN.search(word):
        return None
    else:
        return word


def first_line(text: str) -> str:
    """
    Returns the first non-blank line of a message, stripped.

    :param text: Whole message.
    :return: The subject line.
    """
    for line in text.splitlines():
        if line.strip():
            return line.strip()

    return ""


def find_text_problems(
    subject: str,
    text: str,
    type_prefix_allowed: bool,
) -> list[str]:
    """
    Returns each commit-style rule a subject and its full text break, quoting the offending characters.

    :param subject: Commit subject or PR title.
    :param text: Subject plus any body.
    :param type_prefix_allowed: Whether the repo's house style leads subjects with a type prefix.
    :return: One line per broken rule, empty when the text passes.
    """
    problems: list[str] = []

    if "\u2014" in text:
        problems.append("contains an em dash (U+2014); use a comma, parentheses or two clauses")

    if "\u2026" in text:
        problems.append("contains an ellipsis character (U+2026); type three periods instead")

    if subject.endswith(".") and not subject.endswith("..."):
        problems.append(f"subject ends in a period: `{subject[-20:]}`")

    prefix = TYPE_PREFIX_PATTERN.match(subject)
    if prefix is not None and not type_prefix_allowed:
        problems.append(f"subject opens with a type prefix: `{prefix.group(0).strip()}`")

    for pattern in CLAUDE_TRAILER_PATTERNS:
        trailer = pattern.search(text)
        if trailer is not None:
            problems.append(f"carries a Claude trailer: `{trailer.group(0)}`")

    leader = subject.split(" ", 1)[0] if subject else ""
    if leader.lower() in NOUN_FIRST_LEADERS and not MARK_DONE_PATTERN.match(subject):
        problems.append(
            f"subject leads with `{leader}`, which reads as a noun first; lead with a verb like `Add`, `Fix`, `Show`"
        )

    leak = LEAK_PATTERN.search(text)
    if leak is not None:
        problems.append(
            f"uses `{leak.group(0)}`; name what actually happens instead (a value ends up in, a process still holds)"
        )

    return problems


def text_problems_deny(
    kind: str,
    problems: Sequence[str],
) -> Decision:
    """
    Returns the deny listing every style rule a message breaks.

    :param kind: What the text is (e.g. `Commit message`, `PR title`).
    :param problems: Broken rules, one per line.
    :return: The deny.
    """
    listed = "\n".join(f"- {problem}" for problem in problems)
    return Decision(
        verdict="deny",
        reason=f"{kind} breaks `~/.claude/styles/commit-message-style.md`:\n{listed}",
    )


def check_git_push(arguments: Sequence[str]) -> list[Decision]:
    """
    Returns a deny for a push that sets upstream tracking on the `public` remote.

    :param arguments: Words after `push`.
    :return: A deny, or nothing.
    """
    sets_upstream = False
    positionals: list[str] = []
    index = 0
    while index < len(arguments):
        word = arguments[index]
        index += 1
        if word in PUSH_OPTIONS_WITH_VALUE:
            index += 1
        elif word == "--set-upstream" or (word.startswith("-") and not word.startswith("--") and "u" in word[1:]):
            sets_upstream = True
        elif not word.startswith("-"):
            positionals.append(word)

    if sets_upstream and positionals[:1] == ["public"]:
        return [public_upstream_deny()]
    else:
        return []


def check_git_branch(arguments: Sequence[str]) -> list[Decision]:
    """
    Returns a deny for `git branch` pointing a branch's upstream at the `public` remote.

    :param arguments: Words after `branch`.
    :return: A deny, or nothing.
    """
    for index, word in enumerate(arguments):
        following = arguments[index + 1] if index + 1 < len(arguments) else ""
        sets_public_inline = word.startswith("--set-upstream-to=public/")
        sets_public_by_value = word in ("-u", "--set-upstream-to") and following.startswith("public/")
        if sets_public_inline or sets_public_by_value:
            return [public_upstream_deny()]

    return []


def public_upstream_deny() -> Decision:
    """Returns the deny for upstream tracking on the `public` remote."""
    return Decision(
        verdict="deny",
        reason=(
            "Branches pushed to the `public` remote stay without upstream tracking on purpose, so a bare "
            "`git push` fails instead of publishing by muscle memory. Drop `-u`/`--set-upstream` and push "
            "with `git push public`."
        ),
    )


def check_gh(
    arguments: Sequence[str],
    simple: SimpleCommand,
    parsed: ParsedCommand,
    context: SessionContext,
) -> list[Decision]:
    """
    Returns a deny when `gh pr create` or `gh pr edit` sets a title or body breaking the commit style.

    :param arguments: Words after `gh`.
    :param simple: Simple command, for a heredoc fed to `--body-file -`.
    :param parsed: Whole parsed command, for heredoc bodies.
    :param context: Session state.
    :return: Verdicts reached, possibly empty.
    """
    positionals: list[str] = []
    words: list[str] = []
    index = 0
    while index < len(arguments):
        word = arguments[index]
        index += 1
        if word in GH_OPTIONS_WITH_VALUE:
            index += 1
        elif len(positionals) < 2 and not word.startswith("-"):
            positionals.append(word)
        elif len(positionals) >= 2:
            words.append(word)

    if positionals not in (["pr", "create"], ["pr", "edit"]):
        return []

    title: str | None = None
    body: str | None = None
    index = 0
    while index < len(words):
        word = words[index]
        index += 1
        if word in ("-t", "--title") and index < len(words):
            title = resolve_word(word=words[index], parsed=parsed)
            index += 1
        elif word.startswith("--title="):
            title = resolve_word(word=word.removeprefix("--title="), parsed=parsed)
        elif word in ("-b", "--body") and index < len(words):
            body = resolve_word(word=words[index], parsed=parsed)
            index += 1
        elif word.startswith("--body="):
            body = resolve_word(word=word.removeprefix("--body="), parsed=parsed)
        elif word in ("-F", "--body-file") and index < len(words):
            body = file_message(value=words[index], simple=simple, parsed=parsed)
            index += 1
        elif word.startswith("--body-file="):
            body = file_message(value=word.removeprefix("--body-file="), simple=simple, parsed=parsed)

    decisions: list[Decision] = []
    if title is not None:
        problems = find_text_problems(
            subject=title.strip(),
            text=title,
            type_prefix_allowed=context.type_prefix_allowed,
        )
        if problems:
            decisions.append(text_problems_deny(kind="PR title", problems=problems))

    if body is not None:
        problems = find_text_problems(
            subject="",
            text=body,
            type_prefix_allowed=context.type_prefix_allowed,
        )
        if problems:
            decisions.append(text_problems_deny(kind="PR body", problems=problems))

    return decisions


def check_pr_head(
    arguments: Sequence[str],
    context: SessionContext,
    directory: PurePosixPath | None,
) -> list[Decision]:
    """
    Returns a deny when `gh pr create --head` names a branch the checkout doesn't have.

    `gh pr view` looks a PR up by the local branch's name, so a branch pushed
    under another name leaves the PR unfindable from its own checkout.

    :param arguments: Words after `gh`.
    :param context: Session state.
    :param directory: Directory the command runs in, or None when unknown.
    :return: A deny, or nothing when the head matches or the hook can't judge it.
    """
    if not creates_pr(arguments=arguments):
        return []

    head = option_value(arguments=arguments, names=("-H", "--head"))
    repo = option_value(arguments=arguments, names=("-R", "--repo"))
    if head is None:
        return []
    elif not is_literal_path(word=head):
        return []
    elif not context.local_branches:
        return []
    elif directory is None:
        return []
    elif normalize(path=directory) != normalize(path=context.cwd):
        return []
    elif repo is not None and repo_name(text=repo) not in context.remote_repos:
        return []

    # Drop the owner from `owner:branch`, the form a fork's PR takes.
    branch = head.split(":", 1)[-1]
    if branch in context.local_branches:
        return []

    return [
        Decision(
            verdict="deny",
            reason=(
                f'No local branch is named "{branch}", so `gh pr view` could never find this PR from its own '
                "checkout. Push under the local branch's own name and pass that to `--head`. To keep "
                f'"{branch}", first rename the local branch '
                f"(`git branch --move <local branch> {branch}`), never the default branch."
            ),
        )
    ]


def branch_made_by(simple: SimpleCommand) -> str | None:
    """
    Returns the branch a git command creates or renames a branch to.

    :param simple: Simple command (e.g. `git switch --create foo`).
    :return: The branch's name, or None for any other command.
    """
    invocation = split_program(simple=simple)
    if invocation is None:
        return None
    elif invocation.program != "git":
        return None

    subcommand, arguments, _ = split_git_subcommand(arguments=invocation.arguments)
    if subcommand is None:
        return None
    elif subcommand in BRANCH_CREATING_OPTIONS:
        return option_value(arguments=arguments, names=BRANCH_CREATING_OPTIONS[subcommand])
    elif subcommand != "branch":
        return None

    renames = False
    names: list[str] = []
    for word in arguments:
        if word in BRANCH_RENAMING_OPTIONS:
            renames = True
        elif word.startswith("-"):
            return None
        else:
            names.append(word)

    if not names:
        return None
    elif renames:
        return names[-1]
    else:
        return names[0]


def creates_pr(arguments: Sequence[str]) -> bool:
    """
    Returns whether a `gh` invocation is `gh pr create`.

    :param arguments: Words after `gh`.
    :return: True when `pr` then `create` lead the words, past any `gh` options.
    """
    positionals: list[str] = []
    index = 0
    while index < len(arguments) and len(positionals) < 2:
        word = arguments[index]
        index += 1
        if word in GH_OPTIONS_WITH_VALUE:
            index += 1
        elif not word.startswith("-"):
            positionals.append(word)

    return positionals == ["pr", "create"]


def option_value(
    arguments: Sequence[str],
    names: Sequence[str],
) -> str | None:
    """
    Returns the value an option carries, typed as `--name value` or `--name=value`.

    :param arguments: Words to search.
    :param names: The option's spellings (e.g. `-H` and `--head`).
    :return: The value, or None when the option is absent.
    """
    for index, word in enumerate(arguments):
        if word in names and index + 1 < len(arguments):
            return arguments[index + 1]

        name, equals, value = word.partition("=")
        if equals and name in names:
            return value

    return None


def repo_name(text: str) -> str:
    """
    Returns the `owner/repo` a repo reference points at, lowercased since GitHub ignores case.

    :param text: Reference (e.g. `owner/repo`, `git@github.com:owner/repo.git`).
    :return: The last two path parts, without `.git`.
    """
    path = text.lower().rstrip("/").removesuffix(".git")
    parts = path.replace(":", "/").split("/")
    return "/".join(parts[-2:])


def check_redirects(
    simple: SimpleCommand,
    context: SessionContext,
) -> list[Decision]:
    """
    Returns a deny for each output redirection writing a temp file outside the session's dirs.

    :param simple: Simple command whose redirections to read.
    :param context: Session state.
    :return: Verdicts reached, possibly empty.
    """
    decisions: list[Decision] = []
    for redirect in simple.redirects:
        duplicates_descriptor = redirect.operator == ">&" and (redirect.target.isdigit() or redirect.target == "-")
        if ">" not in redirect.operator or redirect.operator == "<&" or duplicates_descriptor:
            continue
        elif is_stray_temp_path(path=redirect.target, context=context):
            decisions.append(Decision(verdict="deny", reason=stray_temp_reason(path=redirect.target, context=context)))

    return decisions


def check_tee(
    arguments: Sequence[str],
    context: SessionContext,
) -> list[Decision]:
    """
    Returns a deny for each file `tee` writes outside the session's dirs.

    :param arguments: Words after `tee`.
    :param context: Session state.
    :return: Verdicts reached, possibly empty.
    """
    decisions: list[Decision] = []
    for word in arguments:
        if word.startswith("-"):
            continue
        elif is_stray_temp_path(path=word, context=context):
            decisions.append(Decision(verdict="deny", reason=stray_temp_reason(path=word, context=context)))

    return decisions


def is_stray_temp_path(
    path: str,
    context: SessionContext,
) -> bool:
    """
    Returns whether a path sits under a system temp root but outside the dirs Claude sessions use.

    :param path: Path a command writes (e.g. `/tmp/out.txt`).
    :param context: Session state.
    :return: True when the write belongs in the session dir instead.
    """
    relative = temp_relative_path(path=path)
    if relative is None:
        return False
    else:
        return not is_allowed_temp_path(relative=relative, context=context)


def temp_relative_path(path: str) -> PurePosixPath | None:
    """
    Returns a path relative to the system temp root it sits under.

    :param path: Absolute path (e.g. `/private/tmp/claude/x`).
    :return: The path below `/tmp` or `/private/tmp`, or None outside both.
    """
    if not path.startswith("/"):
        return None

    folded = PurePosixPath(normalize(path=path))
    for root in TEMP_ROOTS:
        if folded == root or root in folded.parents:
            return folded.relative_to(root)

    return None


def is_under_temp_root(path: str) -> bool:
    """
    Returns whether a path sits under `/tmp` or `/private/tmp`.

    :param path: Absolute path.
    :return: True under either temp root.
    """
    return temp_relative_path(path=path) is not None


def is_allowed_temp_path(
    relative: PurePosixPath,
    context: SessionContext,
) -> bool:
    """
    Returns whether a path under a temp root sits in a Claude session's own space.

    Any session dir under `/tmp/claude/` passes, not only this session's: a hook
    test builds a fake session dir there on purpose, and older sessions named
    theirs by the full id. The rule's target is a loose file in `/tmp` itself.

    :param relative: Path relative to the temp root (e.g. `claude/1234567/notes.md`).
    :param context: Session state.
    :return: True inside a dir under `/tmp/claude/` or this session's harness scratchpad.
    """
    parts = relative.parts
    in_session_dir = len(parts) >= 3 and parts[0] == "claude"
    in_own_scratchpad = (
        bool(parts) and HARNESS_SCRATCHPAD_PATTERN.match(parts[0]) is not None and context.session_id in parts
    )
    return in_session_dir or in_own_scratchpad


def stray_temp_reason(
    path: str,
    context: SessionContext,
) -> str:
    """
    Returns the deny reason for a temp file outside the session's dirs.

    :param path: Offending path.
    :param context: Session state.
    :return: The reason, naming the session dir to use instead.
    """
    session_dir = claude_session_dir(session_id=context.session_id)
    target = f"`{session_dir}/`" if session_dir is not None else "the session-scoped dir under `/tmp/claude/`"
    return f"`{path}` is a temp path outside this session's dir. Write temporary files under {target} instead."


def touched_paths_from_tool_calls(calls: Iterable[ToolCall]) -> frozenset[str]:
    """
    Returns every absolute path the session edited, or named in an earlier Bash command.

    A path a Bash command names counts because a script handed the path, `awk`
    or a tool's own output writes files without an Edit or Write call the hook
    could see.

    :param calls: Earlier tool calls in order, the in-flight one left out.
    :return: Absolute, folded paths.
    """
    paths: set[str] = set()
    for call in calls:
        if call.name in ("Edit", "MultiEdit", "NotebookEdit", "Write"):
            file_path = call.tool_input.get("file_path") or call.tool_input.get("notebook_path")
            if isinstance(file_path, str) and file_path.startswith("/"):
                paths.add(normalize(path=file_path))
        elif call.name == "Bash":
            command = call.tool_input.get("command")
            if isinstance(command, str):
                paths.update(paths_named_by(command=command, cwd=call.cwd))

    return frozenset(paths)


def paths_named_by(
    command: str,
    cwd: str,
) -> set[str]:
    """
    Returns every file a Bash command names, read or written, made absolute against the cwd it ran in.

    Counts each literal argument, the value of each `NAME=value` assignment, each
    redirect target and the file literals of an inline script that writes. A
    path the command only read counts too: the hook can't tell a read from a
    write it can't see, so only a path no command named gets a prompt.

    :param command: Earlier Bash command from the transcript.
    :param cwd: Directory that command ran in.
    :return: Absolute, folded paths.
    """
    parsed = parse_command(command=command)
    if parsed is None:
        return set()

    paths: set[str] = set()
    for expanded, directory in walk_commands(parsed=parsed, cwd=cwd):
        paths.update(paths_written_by_simple(simple=expanded, parsed=parsed, directory=directory))
        for word in expanded.words:
            value = word.split("=", 1)[1] if ASSIGNMENT_PATTERN.match(word) else word
            if value.startswith("-"):
                continue
            elif not is_literal_path(word=value):
                continue
            elif value.startswith("/"):
                paths.add(normalize(path=value))
            elif directory is not None:
                paths.add(normalize(path=directory / value))

    return paths


def paths_filled_by_command(
    command: str,
    cwd: str,
) -> frozenset[str]:
    """
    Returns every file a Bash command writes content into, made absolute against the cwd it runs in.

    Counts an output redirect, an in-place `sed` or `perl`, `tee`, the
    destination of `cp` or `mv` and the file literals of an inline script that
    writes. Leaves out `rm`, `chmod`, `touch` and `git`, which change a file
    without putting code in it.

    :param command: Command as submitted by the Bash tool call.
    :param cwd: Directory the command line starts in.
    :return: Absolute, folded paths.
    """
    parsed = parse_command(command=command)
    if parsed is None:
        return frozenset()

    paths: set[str] = set()
    for expanded, directory in walk_commands(parsed=parsed, cwd=cwd):
        words: list[str] = []
        for redirect in expanded.redirects:
            duplicates_descriptor = redirect.operator == ">&" and (redirect.target.isdigit() or redirect.target == "-")
            if ">" not in redirect.operator:
                continue
            elif duplicates_descriptor:
                continue
            else:
                words.append(redirect.target)

        invocation = split_program(simple=expanded)
        if invocation is not None:
            words.extend(filled_words(invocation=invocation))
            words.extend(script_written_words(invocation=invocation, simple=expanded, parsed=parsed))

        paths.update(absolute_paths(words=words, directory=directory))

    return frozenset(paths)


def filled_words(invocation: Invocation) -> list[str]:
    """
    Returns the words naming files a program writes content into.

    :param invocation: Program and its arguments.
    :return: File words (relative or absolute), empty for a program that puts no content in a file.
    """
    written = written_words(invocation=invocation)
    if invocation.program in CONTENT_WRITING_PROGRAMS:
        return written
    elif invocation.program in COPYING_PROGRAMS:
        # Keep the destination alone; the source is only read.
        return written[-1:]
    else:
        return []


def paths_written_by_simple(
    simple: SimpleCommand,
    parsed: ParsedCommand,
    directory: PurePosixPath | None,
) -> set[str]:
    """
    Returns every file one simple command writes, made absolute against its directory.

    :param simple: Simple command, chain variables already expanded.
    :param parsed: Whole parsed command, for the heredoc bodies feeding it.
    :param directory: Directory it runs in, or None when unknown.
    :return: Absolute, folded paths; a relative path in an unknown directory is left out.
    """
    words = [redirect.target for redirect in simple.redirects if ">" in redirect.operator]
    invocation = split_program(simple=simple)
    if invocation is not None:
        words.extend(written_words(invocation=invocation))
        words.extend(script_written_words(invocation=invocation, simple=simple, parsed=parsed))

    return absolute_paths(words=words, directory=directory)


def absolute_paths(
    words: Iterable[str],
    directory: PurePosixPath | None,
) -> set[str]:
    """
    Returns the file words that name a literal path, made absolute against a directory.

    :param words: File words (relative or absolute) a command names.
    :param directory: Directory the command runs in, or None when unknown.
    :return: Absolute, folded paths; a relative path in an unknown directory is left out.
    """
    paths: set[str] = set()
    for word in words:
        if not word or not is_literal_path(word=word):
            continue
        elif word.startswith("/"):
            paths.add(normalize(path=word))
        elif directory is not None:
            paths.add(normalize(path=directory / word))

    return paths


def written_words(invocation: Invocation) -> list[str]:
    """
    Returns the words naming files a program writes.

    :param invocation: Program and its arguments.
    :return: File words (relative or absolute), empty for a program that writes none.
    """
    # Skip empty words too, so BSD `sed -i ''` never shifts the script into the files.
    operands = [word for word in invocation.arguments if word and not word.startswith("-")]
    in_place = any(word.startswith(("-i", "--in-place")) for word in invocation.arguments)
    in_place_perl = any(word.startswith("-") and "i" in word[1:] for word in invocation.arguments)

    if invocation.program in WRITING_PROGRAMS:
        return operands
    elif invocation.program == "sed" and in_place:
        # Drop the script unless `-e` carried it.
        has_script_option = "-e" in invocation.arguments
        return operands if has_script_option else operands[1:]
    elif invocation.program == "perl" and in_place_perl:
        return operands[1:]
    elif invocation.program == "git":
        subcommand, sub_arguments, _ = split_git_subcommand(arguments=invocation.arguments)
        if subcommand in WRITING_GIT_SUBCOMMANDS:
            return [word for word in sub_arguments if not word.startswith("-")]
        else:
            return []
    else:
        return []


def script_written_words(
    invocation: Invocation,
    simple: SimpleCommand,
    parsed: ParsedCommand,
) -> list[str]:
    """
    Returns the file literals an inline script names, when the script calls a write function.

    The hook can't run the script to learn which file it writes, so every file
    literal in a writing script counts. Over-counting costs a skipped prompt,
    never a block.

    :param invocation: Program and its arguments.
    :param simple: Simple command, for the heredocs feeding it.
    :param parsed: Whole parsed command, for the heredoc bodies.
    :return: File words (relative or absolute), empty for a script that writes nothing.
    """
    script = inline_script(invocation=invocation, simple=simple, parsed=parsed)
    if script is None:
        return []
    elif any(call in script for call in SCRIPT_WRITE_CALLS):
        return [match.group("path") for match in SCRIPT_PATH_LITERAL_PATTERN.finditer(script)]
    else:
        return []


def inline_script(
    invocation: Invocation,
    simple: SimpleCommand,
    parsed: ParsedCommand,
) -> str | None:
    """
    Returns the script an interpreter runs inline, from `-c`, `-e` or a heredoc on stdin.

    :param invocation: Program and its arguments.
    :param simple: Simple command, for the heredocs feeding it.
    :param parsed: Whole parsed command, for the heredoc bodies.
    :return: Script text, or None for another program or a script read from a file.
    """
    arguments = invocation.arguments
    heredoc_script = "\n".join(parsed.heredoc_bodies[index] for index in simple.heredoc_indexes)
    if PurePosixPath(invocation.program).name not in SCRIPT_INTERPRETERS:
        return None
    elif "-c" in arguments[:-1]:
        return arguments[arguments.index("-c") + 1]
    elif "-e" in arguments[:-1]:
        return arguments[arguments.index("-e") + 1]
    elif not simple.heredoc_indexes:
        return None
    elif not arguments:
        return heredoc_script
    elif arguments[0] != "-":
        # Skip a heredoc feeding a script file: the body is that script's input, not code.
        return None
    else:
        return heredoc_script
