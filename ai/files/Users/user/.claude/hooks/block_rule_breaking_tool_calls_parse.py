"""
Split a Bash command into the simple commands it runs, for `block_rule_breaking_tool_calls.py`.

Import-only (no shebang, not executable): the `block_rule_breaking_tool_calls_*`
modules sit beside the hook that wires them.

Text that is data never reads as a command. A heredoc body comes out of the
command whole and travels beside the simple command it feeds (or, inside a
`$( ... )`, as a marker in the word that substitution sits in), so a commit
message holding `; cd /tmp` or a stray quote splits nothing. Quoted text stays
one word with its quotes removed, the way bash hands it to the program.

The scanner models the subset of bash grammar a tool call uses: quotes,
backslash escapes, `$( ... )` and backticks, separators (`;`, `&`, `|`, `&&`,
`||`, newline, parentheses), redirections and heredocs. Anything it can't
balance (an unclosed quote or substitution) returns None, so a hook built on
it falls through to the normal permission flow instead of guessing.
"""

import re
from dataclasses import dataclass
from dataclasses import replace

# Mark where a heredoc sat inside a word, so the word's reader can swap the body back in.
HEREDOC_MARKER_PATTERN = re.compile("\x00heredoc:(\\d+)\x00")

# End a word on any of these characters outside quotes.
WORD_BREAKERS = frozenset(" \t\n;&|()<>")


@dataclass(frozen=True)
class Redirect:
    """Represents one redirection on a simple command (e.g. `> out.txt`)."""

    operator: str
    target: str


@dataclass(frozen=True)
class SimpleCommand:
    """
    Represents one simple command of a command line.

    Holds its words, redirections, the heredocs feeding it, how deep in
    `( ... )` it runs and whether a `|` hands its output to the next command.
    """

    words: tuple[str, ...]
    raw_words: tuple[str, ...]
    redirects: tuple[Redirect, ...]
    heredoc_indexes: tuple[int, ...]
    subshell_depth: int
    pipes_into_next: bool


@dataclass(frozen=True)
class ParsedCommand:
    """
    Represents a whole Bash command line split into its simple commands.

    `substitutions` holds each `$( ... )` and backtick body, parsed the same way.
    """

    commands: tuple[SimpleCommand, ...]
    heredoc_bodies: tuple[str, ...]
    substitutions: tuple["ParsedCommand", ...]

    def expand_heredocs(
        self,
        word: str,
    ) -> str:
        """
        Returns the word with each heredoc marker replaced by the heredoc's body.

        :param word: Word as parsed (e.g. the `-m` value `$(cat <marker>\n)`).
        :return: Word with every heredoc body spliced back in.
        """
        return HEREDOC_MARKER_PATTERN.sub(
            lambda match: self.heredoc_bodies[int(match.group(1))],
            word,
        )


@dataclass
class _PendingHeredoc:
    """Holds a heredoc whose body starts after the next newline."""

    delimiter: str
    strip_tabs: bool
    index: int


@dataclass
class _ScanState:
    """Holds everything the scanner has built so far."""

    text: str
    position: int
    contexts: list[str]
    bodies: list[str]
    pending: list[_PendingHeredoc]
    commands: list[SimpleCommand]
    words: list[str]
    raw_words: list[str]
    redirects: list[Redirect]
    heredoc_indexes: list[int]
    word: list[str]
    raw: list[str]
    in_word: bool
    redirect_operator: str | None
    subshell_depth: int


def parse_command(command: str) -> ParsedCommand | None:
    """
    Splits a Bash command line into simple commands, pulling heredoc bodies out as data.

    :param command: Command as submitted by the Bash tool call.
    :return: The parsed command, or None when a quote or substitution never closes.
    """
    state = _ScanState(
        text=command,
        position=0,
        contexts=[],
        bodies=[],
        pending=[],
        commands=[],
        words=[],
        raw_words=[],
        redirects=[],
        heredoc_indexes=[],
        word=[],
        raw=[],
        in_word=False,
        redirect_operator=None,
        subshell_depth=0,
    )

    substitutions: list[ParsedCommand] = []
    substitution_start: int | None = None
    while state.position < len(state.text):
        if state.contexts:
            _scan_nested(state=state)
        else:
            _scan_top(state=state)

        # Parse a substitution's body once its outermost level closes; the nested ones come out of that parse.
        is_inside = _inside_substitution(state=state)
        if is_inside and substitution_start is None:
            substitution_start = state.position
        elif not is_inside and substitution_start is not None:
            body = parse_command(command=state.text[substitution_start : state.position - 1])
            substitution_start = None
            if body is not None:
                substitutions.append(body)

    if state.contexts:
        return None

    _end_command(state=state)
    return ParsedCommand(
        commands=tuple(state.commands),
        heredoc_bodies=tuple(state.bodies),
        substitutions=tuple(substitutions),
    )


def _inside_substitution(state: _ScanState) -> bool:
    """
    Returns whether the scanner sits inside a `$( ... )` or backticks, at any depth.

    :param state: Scanner state.
    :return: True when characters belong to a substitution and stay literal.
    """
    for context in state.contexts:
        if context in ("$(", "`", "("):
            return True

    return False


def _append(
    state: _ScanState,
    word_text: str,
    raw_text: str,
) -> None:
    """
    Appends text to the current word and its as-typed twin.

    :param state: Scanner state.
    :param word_text: Text the program will see (quotes removed).
    :param raw_text: Text exactly as typed.
    """
    state.word.append(word_text)
    state.raw.append(raw_text)
    state.in_word = True


def _end_word(state: _ScanState) -> None:
    """
    Closes the current word, filing it as a redirect target when an operator waits on one.

    :param state: Scanner state.
    """
    if not state.in_word:
        return

    word = "".join(state.word)
    raw = "".join(state.raw)
    state.word = []
    state.raw = []
    state.in_word = False

    if state.redirect_operator is not None:
        state.redirects.append(Redirect(operator=state.redirect_operator, target=word))
        state.redirect_operator = None
    else:
        state.words.append(word)
        state.raw_words.append(raw)


def _end_command(state: _ScanState) -> None:
    """
    Closes the current simple command, dropping it when it holds nothing.

    :param state: Scanner state.
    """
    _end_word(state=state)

    if state.words or state.redirects or state.heredoc_indexes:
        state.commands.append(
            SimpleCommand(
                words=tuple(state.words),
                raw_words=tuple(state.raw_words),
                redirects=tuple(state.redirects),
                heredoc_indexes=tuple(state.heredoc_indexes),
                subshell_depth=state.subshell_depth,
                pipes_into_next=False,
            )
        )

    state.words = []
    state.raw_words = []
    state.redirects = []
    state.heredoc_indexes = []
    state.redirect_operator = None


def _end_piped_command(state: _ScanState) -> None:
    """
    Closes the current simple command at a `|` and marks it as feeding the next one.

    Marks the last command filed, so a pipe after `( ... )` marks the subshell's last command.

    :param state: Scanner state.
    """
    _end_command(state=state)

    if state.commands:
        state.commands[-1] = replace(state.commands[-1], pipes_into_next=True)


def _consume_heredoc_bodies(state: _ScanState) -> None:
    """
    Reads every pending heredoc body starting after the newline at the current position.

    Leaves the position just past the last terminator line, so the body never
    reaches the scanner as command text.

    :param state: Scanner state, positioned on a newline.
    """
    position = state.position + 1

    for heredoc in state.pending:
        lines: list[str] = []
        while position < len(state.text):
            line_end = state.text.find("\n", position)
            if line_end == -1:
                line_end = len(state.text)

            line = state.text[position:line_end]
            position = line_end + 1
            candidate = line.lstrip("\t") if heredoc.strip_tabs else line
            if candidate == heredoc.delimiter:
                break
            else:
                lines.append(line)

        body = "\n".join(lines)
        if lines:
            body += "\n"
        state.bodies[heredoc.index] = body

    state.pending = []

    # Step back onto the terminator's newline, so the caller's newline handling runs once.
    state.position = min(position, len(state.text)) - 1


def _read_heredoc_delimiter(state: _ScanState) -> str:
    """
    Reads the delimiter word after `<<`, removing its quotes.

    :param state: Scanner state, positioned just past the `<<` (and any `-`).
    :return: The delimiter the body's terminator line must match.
    """
    while state.position < len(state.text) and state.text[state.position] in " \t":
        state.position += 1

    delimiter: list[str] = []
    quote: str | None = None
    while state.position < len(state.text):
        character = state.text[state.position]
        if quote is not None:
            if character == quote:
                quote = None
            else:
                delimiter.append(character)
        elif character in ("'", '"'):
            quote = character
        elif character == "\\":
            state.position += 1
            if state.position < len(state.text):
                delimiter.append(state.text[state.position])
        elif character in WORD_BREAKERS:
            break
        else:
            delimiter.append(character)
        state.position += 1

    return "".join(delimiter)


def _start_heredoc(state: _ScanState) -> int:
    """
    Registers the heredoc whose operator starts at the current position.

    :param state: Scanner state, positioned on the first `<` of `<<`.
    :return: The heredoc's index into the parsed bodies.
    """
    state.position += 2
    strip_tabs = state.position < len(state.text) and state.text[state.position] == "-"
    if strip_tabs:
        state.position += 1

    delimiter = _read_heredoc_delimiter(state=state)
    index = len(state.bodies)
    state.bodies.append("")
    state.pending.append(_PendingHeredoc(delimiter=delimiter, strip_tabs=strip_tabs, index=index))
    return index


def _scan_nested(state: _ScanState) -> None:
    """
    Scans one step inside quotes or a substitution.

    :param state: Scanner state with at least one open context.
    """
    context = state.contexts[-1]
    character = state.text[state.position]
    following = state.text[state.position + 1] if state.position + 1 < len(state.text) else ""
    literal = _inside_substitution(state=state)

    if context == "'":
        if character == "'":
            state.contexts.pop()
            if literal:
                _append(state=state, word_text=character, raw_text=character)
            else:
                state.raw.append(character)
        else:
            _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    elif context == '"':
        if character == "\\" and following:
            if literal or following not in '$`"\\\n':
                _append(state=state, word_text=character + following, raw_text=character + following)
            else:
                _append(state=state, word_text=following, raw_text=character + following)
            state.position += 2
        elif character == '"':
            state.contexts.pop()
            if literal:
                _append(state=state, word_text=character, raw_text=character)
            else:
                state.raw.append(character)
            state.position += 1
        elif character == "$" and following == "(":
            state.contexts.append("$(")
            _append(state=state, word_text="$(", raw_text="$(")
            state.position += 2
        elif character == "`":
            state.contexts.append("`")
            _append(state=state, word_text=character, raw_text=character)
            state.position += 1
        else:
            _append(state=state, word_text=character, raw_text=character)
            state.position += 1
    elif context == "`":
        if character == "`":
            state.contexts.pop()
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    else:
        _scan_substitution(state=state)


def _scan_substitution(state: _ScanState) -> None:
    """
    Scans one step inside `$( ... )` or a parenthesis nested in one, keeping text literal.

    :param state: Scanner state whose innermost context is `$(` or `(`.
    """
    character = state.text[state.position]
    following = state.text[state.position + 1] if state.position + 1 < len(state.text) else ""
    after_following = state.text[state.position + 2] if state.position + 2 < len(state.text) else ""

    if character == "\\" and following:
        _append(state=state, word_text=character + following, raw_text=character + following)
        state.position += 2
    elif character in ("'", '"', "`"):
        state.contexts.append(character)
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    elif character == "$" and following == "(":
        state.contexts.append("$(")
        _append(state=state, word_text="$(", raw_text="$(")
        state.position += 2
    elif character == "(":
        state.contexts.append("(")
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    elif character == ")":
        state.contexts.pop()
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    elif character == "<" and following == "<" and after_following != "<":
        index = _start_heredoc(state=state)
        marker = f"\x00heredoc:{index}\x00"
        _append(state=state, word_text=marker, raw_text=marker)
    elif character == "\n" and state.pending:
        _append(state=state, word_text=character, raw_text=character)
        _consume_heredoc_bodies(state=state)
        state.position += 1
    else:
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1


def _scan_top(state: _ScanState) -> None:
    """
    Scans one step at the top level, where words, separators and redirections live.

    :param state: Scanner state with no open context.
    """
    character = state.text[state.position]
    following = state.text[state.position + 1] if state.position + 1 < len(state.text) else ""

    if character in " \t":
        _end_word(state=state)
        state.position += 1
    elif character == "\n":
        _end_command(state=state)
        if state.pending:
            _consume_heredoc_bodies(state=state)
        state.position += 1
    elif character == "\\":
        if following == "\n":
            state.position += 2
        elif following:
            _append(state=state, word_text=following, raw_text=character + following)
            state.position += 2
        else:
            state.position += 1
    elif character in ("'", '"'):
        state.contexts.append(character)
        state.raw.append(character)
        state.in_word = True
        state.position += 1
    elif character == "$" and following == "(":
        state.contexts.append("$(")
        _append(state=state, word_text="$(", raw_text="$(")
        state.position += 2
    elif character == "`":
        state.contexts.append("`")
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1
    elif character == "#" and not state.in_word:
        line_end = state.text.find("\n", state.position)
        state.position = len(state.text) if line_end == -1 else line_end
    elif character == "&" and following == ">":
        _end_word(state=state)
        _scan_redirect(state=state, prefix="&")
    elif character == "(":
        _end_command(state=state)
        state.subshell_depth += 1
        state.position += 1
    elif character == ")":
        _end_command(state=state)
        state.subshell_depth = max(state.subshell_depth - 1, 0)
        state.position += 1
    elif character == "|" and following == "|":
        _end_command(state=state)
        state.position += 2
    elif character == "|":
        _end_piped_command(state=state)
        state.position += 1
    elif character in ";&":
        _end_command(state=state)
        state.position += 1
    elif character in "<>":
        _scan_redirect(state=state, prefix="")
    else:
        _append(state=state, word_text=character, raw_text=character)
        state.position += 1


def _scan_redirect(
    state: _ScanState,
    prefix: str,
) -> None:
    """
    Scans a redirection operator, registering a heredoc when the operator opens one.

    A file-descriptor number typed flush against the operator (`2>`) belongs to
    the operator, not to the command's words.

    :param state: Scanner state, positioned on the operator (or on the `&` of `&>`).
    :param prefix: Characters already known to lead the operator (`&` for `&>`), or "".
    """
    if state.in_word and "".join(state.word).isdigit() and state.redirect_operator is None:
        state.word = []
        state.raw = []
        state.in_word = False
    else:
        _end_word(state=state)

    text = state.text
    start = state.position + len(prefix)
    if text.startswith("<<<", start):
        operator = "<<<"
    elif text.startswith("<<", start):
        state.position = start
        index = _start_heredoc(state=state)
        state.heredoc_indexes.append(index)
        return
    else:
        operator = None
        for candidate in (">>", ">|", ">&", "<&", "<>", ">", "<"):
            if text.startswith(candidate, start):
                operator = candidate
                break

    if operator is None:
        state.position += 1
        return

    state.redirect_operator = prefix + operator
    state.position = start + len(operator)
