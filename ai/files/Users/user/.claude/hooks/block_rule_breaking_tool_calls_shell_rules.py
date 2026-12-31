"""
Decide whether a Bash command spells something this machine or session can't use well.

Import-only (no shebang, not executable): `block_rule_breaking_tool_calls.py` wires
these rules beside the ones in `block_rule_breaking_tool_calls_rules.py`. They judge
the parsed command alone, with no session context.

Each rule reads commands and their words, never raw text, so a command quoted in an
argument or written into a heredoc stays quiet.

- A pipeline never redoes work the upstream command does through a flag of its own.
- A background command never ends in a trim, which hides its progress.
- A flag's spelling matches the build (GNU or BSD) of the tool it's handed to.
"""

import re
from collections.abc import Callable
from collections.abc import Iterator
from collections.abc import Sequence
from dataclasses import dataclass

from block_rule_breaking_tool_calls_parse import ParsedCommand
from block_rule_breaking_tool_calls_parse import SimpleCommand
from block_rule_breaking_tool_calls_rules import Decision
from block_rule_breaking_tool_calls_rules import Invocation
from block_rule_breaking_tool_calls_rules import split_program

BACKGROUND_TAIL_GUIDANCE = (
    "tail can't know which lines are the last ones until the command exits, so the output file stays empty for the"
    " whole run."
)

BACKGROUND_HEAD_GUIDANCE = (
    "head ends the run early: once it has its lines and exits, the command dies on its next write."
)

BACKGROUND_TRIM_REASON = """Drop the trailing trim from this background command, so its output file fills as it runs.

{guidance}

Read the output file partway through (or watch it with Monitor) to report progress, then trim the finished file with tail if the log runs long."""

# List the tools whose BSD build takes no long option at all.
SHORT_OPTION_ONLY_BSD_TOOLS = frozenset(
    [
        "awk",
        "sed",
        "xargs",
    ]
)

SHORT_FLAGS_PATTERN = re.compile(r"-[A-Za-z0-9]+")
LONG_FLAG_PATTERN = re.compile(r"--[A-Za-z]")

# Match a flag cluster holding `-j` or `-v`, which GNU date has no counterpart for.
BSD_DATE_FLAG_PATTERN = re.compile(r"-[A-Za-z0-9]*[jv]")

# Match a flag cluster ending in `-f`, which takes a format only on BSD stat.
STAT_FORMAT_FLAG_PATTERN = re.compile(r"-[A-Za-z0-9]*f$")

LONG_FLAG_GUIDANCE = """It has no long options at all and would abort with "illegal option -- -". Rewrite using short flags (sed -n '14,35p', not sed --quiet '14,35p'); check the manual page for the short spelling.

To print a line range out of a file, skip the shell entirely and call Read with offset/limit."""

DATE_GUIDANCE = 'Use the GNU spelling: date --date="2026-06-30" "+%A %b %e", not date -j -f "%Y-%m-%d" 2026-06-30.'

STAT_GUIDANCE = 'Use the GNU spelling: stat --format="%s" file, not stat -f "%z" file.'

WRONG_BUILD_REASON = """The {tool} on this machine is the {installed_build} build, not the {flag_build} one that flag spelling comes from.

{guidance}

This machine mixes builds (GNU date, readlink, stat; BSD awk, sed, xargs), so check `<tool> --version` before reaching for a platform-specific flag."""

FOLD_BASE64_GUIDANCE = """Fold the decode into the jq expression gh runs itself:

    gh api <endpoint> --jq '.content | @base64d'

jq's @base64d handles the newlines GitHub wraps the payload in, so no separate un-wrapping stage is needed either."""

FOLD_JQ_GUIDANCE = """Hand the filter to gh instead of piping into jq:

    gh api <endpoint> --jq '<filter>'

gh runs the same jq over the response and --jq takes every filter the standalone jq does."""

FOLD_HEAD_GUIDANCE = """Cap the listing with git log's own flag:

    git log --oneline --max-count=<n>

--max-count counts commits where head counts lines, so the two agree only while --oneline keeps each commit on one line."""

NATIVE_FLAG_REASON = """This pipeline redoes work the upstream command already does through a flag of its own.

{guidance}

The rewrite also drops the permission prompt: validate_bash_command.sh vets a single command, so a pipeline falls through where the folded form auto-allows."""


@dataclass(frozen=True)
class BuildFlag:
    """Represents a flag spelling only one build of its tool accepts."""

    tool: str
    flag_build: str
    guidance: str


def with_substitutions(parsed: ParsedCommand) -> Iterator[ParsedCommand]:
    """
    Yields a command line, then each `$( ... )` body inside it at any depth.

    :param parsed: Whole parsed command.
    :return: The command line and its substitution bodies.
    """
    yield parsed

    for body in parsed.substitutions:
        yield from with_substitutions(parsed=body)


def pipelines(parsed: ParsedCommand) -> list[list[SimpleCommand]]:
    """
    Returns the command line's pipelines, each as its stages in order.

    :param parsed: Whole parsed command.
    :return: One list per pipeline; a command with no pipe is a list of one.
    """
    found: list[list[SimpleCommand]] = []
    stages: list[SimpleCommand] = []
    for simple in parsed.commands:
        stages.append(simple)
        if not simple.pipes_into_next:
            found.append(stages)
            stages = []

    return found


def bare_program(simple: SimpleCommand) -> str:
    """
    Returns the program a pipeline stage runs directly.

    :param simple: Pipeline stage.
    :return: Program name, or "" when the stage runs none or runs it through a wrapper (`xargs base64`).
    """
    invocation = split_program(simple=simple)
    if invocation is None:
        return ""
    elif invocation.wrapped:
        return ""
    else:
        return invocation.program


def check_background_trim(
    parsed: ParsedCommand,
    run_in_background: bool,
) -> list[Decision]:
    """
    Returns a deny when a background command ends any of its pipelines in `tail` or `head`.

    Reading the task's output file mid-run is the only progress report a
    background command gives, and the trim hides it.

    :param parsed: Whole parsed command.
    :param run_in_background: Whether the tool call runs in the background.
    :return: The deny, or an empty list.
    """
    if not run_in_background:
        return []

    last_programs: list[str] = []
    for stages in pipelines(parsed=parsed):
        if len(stages) > 1:
            last_programs.append(bare_program(simple=stages[-1]))

    if "tail" in last_programs:
        guidance = BACKGROUND_TAIL_GUIDANCE
    elif "head" in last_programs:
        guidance = BACKGROUND_HEAD_GUIDANCE
    else:
        return []

    return [Decision(verdict="deny", reason=BACKGROUND_TRIM_REASON.format(guidance=guidance))]


def check_build_flags(
    parsed: ParsedCommand,
    read_build: Callable[[str], str],
) -> list[Decision]:
    """
    Returns a deny per flag whose spelling the installed build of its tool would reject.

    This machine mixes builds, so the mistake runs both ways: a GNU long flag
    reaching a BSD tool and a BSD-only short flag reaching a GNU one.

    :param parsed: Whole parsed command.
    :param read_build: Returns the installed build of a tool ("GNU" or "BSD"); called only once a flag needs it.
    :return: Denies, possibly empty.
    """
    decisions: list[Decision] = []
    for line in with_substitutions(parsed=parsed):
        for simple in line.commands:
            for program, arguments in programs_with_arguments(simple=simple):
                flag = build_flag(program=program, arguments=arguments)
                if flag is None:
                    continue

                installed_build = read_build(flag.tool)
                if installed_build == flag.flag_build:
                    continue

                reason = WRONG_BUILD_REASON.format(
                    tool=flag.tool,
                    installed_build=installed_build,
                    flag_build=flag.flag_build,
                    guidance=flag.guidance,
                )
                decisions.append(Decision(verdict="deny", reason=reason))

    return decisions


def programs_with_arguments(simple: SimpleCommand) -> list[tuple[str, tuple[str, ...]]]:
    """
    Returns the program a command runs, plus any `xargs` running it, each with the words after it.

    `split_program` reads past `xargs` to the program it runs, so its own flags need this second look.

    :param simple: Simple command to read.
    :return: Pairs of program and arguments.
    """
    invocation = split_program(simple=simple)
    program_index = len(simple.words)
    if invocation is not None:
        program_index -= len(invocation.arguments) + 1

    found: list[tuple[str, tuple[str, ...]]] = []
    for index, word in enumerate(simple.words[:program_index]):
        if word == "xargs":
            found.append((word, simple.words[index + 1 :]))

    if invocation is not None:
        found.append((invocation.program, invocation.arguments))

    return found


def build_flag(
    program: str,
    arguments: Sequence[str],
) -> BuildFlag | None:
    """
    Returns the build-specific flag a program is handed, or None.

    :param program: Program name (e.g. `sed`).
    :param arguments: Words after it.
    :return: The flag's tool, the build it belongs to and how to respell it.
    """
    if program in SHORT_OPTION_ONLY_BSD_TOOLS:
        if leading_flag_index(arguments=arguments, pattern=LONG_FLAG_PATTERN) is not None:
            return BuildFlag(tool=program, flag_build="GNU", guidance=LONG_FLAG_GUIDANCE)
    elif program == "date":
        if leading_flag_index(arguments=arguments, pattern=BSD_DATE_FLAG_PATTERN) is not None:
            return BuildFlag(tool=program, flag_build="BSD", guidance=DATE_GUIDANCE)
    elif program == "stat":
        index = leading_flag_index(arguments=arguments, pattern=STAT_FORMAT_FLAG_PATTERN)
        if index is not None and "".join(arguments[index + 1 : index + 2]).startswith("%"):
            return BuildFlag(tool=program, flag_build="BSD", guidance=STAT_GUIDANCE)

    return None


def leading_flag_index(
    arguments: Sequence[str],
    pattern: re.Pattern[str],
) -> int | None:
    """
    Returns where a flag matching the pattern sits in the option block opening the arguments.

    Stops at the first word that isn't a flag, so a `--` inside a later script or
    pattern argument never counts.

    :param arguments: Words after the program.
    :param pattern: Flag to look for.
    :return: Index of the first match, or None.
    """
    for index, word in enumerate(arguments):
        if pattern.match(word):
            return index
        elif not SHORT_FLAGS_PATTERN.fullmatch(word):
            return None

    return None


def check_native_flag_pipes(parsed: ParsedCommand) -> list[Decision]:
    """
    Returns a deny per pipeline whose upstream command already does the later stage's work.

    :param parsed: Whole parsed command.
    :return: Denies, possibly empty.
    """
    decisions: list[Decision] = []
    for line in with_substitutions(parsed=parsed):
        for stages in pipelines(parsed=line):
            guidance = native_flag_guidance(stages=stages)
            if guidance is not None:
                decisions.append(native_flag_deny(guidance=guidance))

    return decisions


def native_flag_guidance(stages: list[SimpleCommand]) -> str | None:
    """
    Returns the folded form of a pipeline, or None when it has none.

    :param stages: One pipeline's stages in order.
    :return: Guidance naming the flag to use.
    """
    for index, stage in enumerate(stages):
        invocation = split_program(simple=stage)
        if invocation is None:
            continue

        downstream: list[str] = []
        for later_stage in stages[index + 1 :]:
            downstream.append(bare_program(simple=later_stage))

        if is_gh_api(invocation=invocation) and "base64" in downstream:
            return FOLD_BASE64_GUIDANCE
        elif is_gh_api(invocation=invocation) and "jq" in downstream:
            return FOLD_JQ_GUIDANCE
        elif prints_one_line_per_commit(invocation=invocation) and downstream[:1] == ["head"]:
            # Allow no stage between: --max-count counts commits, so the swap holds only on unreshaped lines.
            return FOLD_HEAD_GUIDANCE

    return None


def is_gh_api(invocation: Invocation) -> bool:
    """
    Returns whether an invocation is a `gh api` fetch.

    :param invocation: Program and arguments.
    :return: True for `gh api ...`.
    """
    return invocation.program == "gh" and invocation.arguments[:1] == ("api",)


def prints_one_line_per_commit(invocation: Invocation) -> bool:
    """
    Returns whether an invocation is a `git log` listing with exactly one line per commit.

    :param invocation: Program and arguments.
    :return: True for `git log --oneline`, False once `--graph` adds continuation lines.
    """
    if invocation.program != "git":
        return False
    elif invocation.arguments[:1] != ("log",):
        return False
    elif "--graph" in invocation.arguments:
        return False
    else:
        return "--oneline" in invocation.arguments


def native_flag_deny(guidance: str) -> Decision:
    """
    Builds the deny for a pipeline that redoes upstream work.

    :param guidance: Folded form to use instead.
    :return: The deny.
    """
    return Decision(verdict="deny", reason=NATIVE_FLAG_REASON.format(guidance=guidance))
