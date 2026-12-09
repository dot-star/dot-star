"""
Check hand-written shell against the `shell-style.md` rules `shfmt` leaves alone.

Import-only (no shebang, not executable): `check_style_rules.py` runs it.

- One declaration per `local`.
- Every `curl` passes `--user-agent ""`.
- No `&&`/`||` one-liner standing in for an `if` inside a function: a test
  command heading the chain (`[[ -z x ]] && return`) or an `||` handing off to
  a real command (`git fetch || echo "offline"`). Plain `&&` sequences and
  fail-fast tails (`|| return 1`, `|| exit`, `|| true`) stay, since neither
  branches on anything the reader has to expand.
- No unmatched `'` or `"` in a comment inside a `$( ... )` or `<( ... )`: bash
  3.2, the one macOS ships, reads it as an open string and fails to parse.
"""

import re

from style_rules_findings import Finding

LOCAL_RULE = "shell-one-local-per-line"
CURL_RULE = "shell-curl-user-agent"
ONE_LINER_RULE = "shell-and-or-one-liner"
SUBSTITUTION_COMMENT_QUOTE_RULE = "shell-substitution-comment-quote"

# Match `name() {`, `function name {` or `function name() {`, the brace optional for the brace-on-next-line form.
FUNCTION_OPENER = re.compile(
    r"^\s*(?:function\s+[A-Za-z_][A-Za-z0-9_:.-]*\s*(?:\(\))?|[A-Za-z_][A-Za-z0-9_:.-]*\s*\(\))\s*(\{)?\s*$"
)
ANSI_C_QUOTE = "$'"
CONDITION_KEYWORD = re.compile(r"^\s*(?:if|elif|while|until)\b")
TEST_HEAD = re.compile(r"^\s*(?:\[\[?\s|test\s)")

# Match `curl` run as a command with arguments; a bare `curl` line is a package name in a list.
CURL_COMMAND = re.compile(r"(?:^\s*|[;&|(]\s*|\bcommand\s+)curl\s+\S")

# Accept only the empty user agent, which drops the header; a named one tells every server who is calling.
EMPTY_USER_AGENT = '--user-agent ""'
HEREDOC_START = re.compile(r"<<(-?)\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?")
FAIL_FAST_TAIL = re.compile(r"^(?:true|:|return(?:\s+\S+)?|exit(?:\s+\S+)?|\{)$")
LINE_CONTINUATIONS = ("\\", "&&", "||", "|")


def find_shell_violations(
    lines: list[str],
) -> list[Finding]:
    """
    Returns every shell-style finding in a shell file.

    :param lines: The file's lines, without trailing newlines.
    :return: Findings ordered by line.
    """
    code_lines = blank_strings_comments_and_heredocs(
        text="\n".join(lines),
        keep_comments=False,
    ).split("\n")
    findings: list[Finding] = []
    function_depth = 0
    awaiting_brace = False
    for first_line, last_line in _logical_command_spans(code_lines=code_lines):
        code = " ".join(code_lines[first_line - 1 : last_line]).replace("\\", " ")
        raw = " ".join(lines[first_line - 1 : last_line])
        if _declares_several_locals(code=code):
            findings.append(
                Finding(
                    rule=LOCAL_RULE,
                    first_line=first_line,
                    last_line=last_line,
                    message="declare one variable per `local`",
                )
            )
        if CURL_COMMAND.search(code) and EMPTY_USER_AGENT not in raw:
            findings.append(
                Finding(
                    rule=CURL_RULE,
                    first_line=first_line,
                    last_line=last_line,
                    message='pass `--user-agent ""` to `curl` so it sends no user-agent header',
                )
            )
        if function_depth > 0 and _is_and_or_one_liner(code=code):
            findings.append(
                Finding(
                    rule=ONE_LINER_RULE,
                    first_line=first_line,
                    last_line=last_line,
                    message="write an explicit `if` block instead of an `&&`/`||` one-liner",
                )
            )
        opener = FUNCTION_OPENER.match(code)
        if opener is not None and opener.group(1) is not None:
            function_depth += 1
        elif opener is not None:
            awaiting_brace = True
        elif awaiting_brace and code.strip() == "{":
            function_depth += 1
            awaiting_brace = False
        else:
            function_depth = _next_function_depth(code=code, depth=function_depth)
    for line_number in _unmatched_quote_comment_lines(lines=lines):
        findings.append(
            Finding(
                rule=SUBSTITUTION_COMMENT_QUOTE_RULE,
                first_line=line_number,
                last_line=line_number,
                message="reword this comment without its unmatched quote; bash 3.2 reads it as an open string inside `$( )` or `<( )`",
            )
        )
    findings.sort(key=lambda finding: finding.first_line)
    return findings


def _unmatched_quote_comment_lines(
    lines: list[str],
) -> list[int]:
    """
    Returns the line numbers of comments inside a `$( ... )` or `<( ... )` holding an odd count of `'` or `"`.

    :param lines: The file's lines, without trailing newlines.
    :return: Line numbers in order.
    """
    blanked_lines = blank_strings_comments_and_heredocs(
        text="\n".join(lines),
        keep_comments=True,
    ).split("\n")
    flagged: list[int] = []
    depth = 0
    for line_number, line in enumerate(blanked_lines, start=1):
        index = 0
        while index < len(line):
            character = line[index]
            if character == "\\":
                index += 2
                continue
            elif line.startswith(("$(", "<("), index):
                depth += 1
                index += 2
                continue
            elif character == "#" and (index == 0 or line[index - 1] in " \t;"):
                comment = line[index:]
                if depth > 0 and (comment.count("'") % 2 == 1 or comment.count('"') % 2 == 1):
                    flagged.append(line_number)
                break
            elif depth > 0 and character == "(":
                depth += 1
            elif depth > 0 and character == ")":
                depth -= 1
            index += 1
    return flagged


def blank_strings_comments_and_heredocs(
    text: str,
    keep_comments: bool,
) -> str:
    """
    Returns `text` with quoted string contents and heredoc bodies blanked, comments too unless kept.

    Newlines survive everywhere, so line numbers still line up with the source;
    the quotes themselves stay so word boundaries do too (`"a b"` becomes `""`).

    :param text: A whole shell file.
    :param keep_comments: True leaves `#` comments in place (e.g. for the comment
        checks); False blanks them along with the strings.
    :return: The file's code, one output line per input line.
    """
    result: list[str] = []
    quote: str | None = None
    heredoc_terminators: list[tuple[str, bool]] = []
    in_heredoc: tuple[str, bool] | None = None

    # Count open parens per `$(` entered from inside double quotes; closing the last one returns to the quote.
    substitution_depths: list[int] = []

    arithmetic_depth = 0
    index = 0
    line_start = True
    while index < len(text):
        character = text[index]
        next_character = text[index + 1] if index + 1 < len(text) else ""
        if in_heredoc is not None:
            line_end = text.find("\n", index)
            if line_end == -1:
                line_end = len(text)
            body_line = text[index:line_end]
            terminator, strip_tabs = in_heredoc
            candidate = body_line.lstrip("\t") if strip_tabs else body_line
            if candidate == terminator:
                in_heredoc = heredoc_terminators.pop(0) if heredoc_terminators else None
            if line_end < len(text):
                result.append("\n")
            index = line_end + 1
            line_start = True
            continue
        if character == "\n":
            result.append(character)
            line_start = True
            if quote is None and heredoc_terminators:
                in_heredoc = heredoc_terminators.pop(0)
            index += 1
            continue
        if quote is not None:
            # Honor a backslash inside double quotes and `$'...'`, where it can escape the closing quote.
            if character == "\\" and quote in ('"', ANSI_C_QUOTE) and next_character not in ("", "\n"):
                index += 2
                continue
            elif quote == '"' and text.startswith("$(", index) and not text.startswith("$((", index):
                # Read a command substitution inside double quotes as code, so its own quotes nest.
                substitution_depths.append(1)
                quote = None
                result.append("$(")
                index += 2
                continue
            elif character == quote[-1]:
                quote = None
                result.append(character)
        elif substitution_depths and arithmetic_depth == 0 and character == "(" and not text.startswith("((", index):
            substitution_depths[-1] += 1
            result.append(character)
        elif substitution_depths and arithmetic_depth == 0 and character == ")":
            substitution_depths[-1] -= 1
            if substitution_depths[-1] == 0:
                substitution_depths.pop()
                quote = '"'
            result.append(character)
        elif character == "\\" and next_character not in ("", "\n"):
            result.append(text[index : index + 2])
            index += 2
            line_start = False
            continue
        elif character == "$" and next_character == "'":
            quote = ANSI_C_QUOTE
            result.append("$'")
            index += 2
            line_start = False
            continue
        elif character in ("'", '"'):
            quote = character
            result.append(character)
        elif character == "#" and (line_start or text[index - 1] in " \t;"):
            comment_end = text.find("\n", index)
            if comment_end == -1:
                comment_end = len(text)
            if keep_comments:
                result.append(text[index:comment_end])
            index = comment_end
            continue
        elif text.startswith("((", index) or arithmetic_depth > 0:
            arithmetic_depth = _next_arithmetic_depth(text=text, index=index, depth=arithmetic_depth)
            result.append(character)
        elif text.startswith("<<<", index):
            result.append("<<<")
            index += 3
            line_start = False
            continue
        else:
            heredoc = HEREDOC_START.match(text, index)
            if heredoc is not None:
                heredoc_terminators.append((heredoc.group(2), heredoc.group(1) == "-"))
                result.append(heredoc.group(0))
                index = heredoc.end()
                line_start = False
                continue
            result.append(character)
        if not character.isspace():
            line_start = False
        index += 1
    return "".join(result)


def _next_arithmetic_depth(
    text: str,
    index: int,
    depth: int,
) -> int:
    """
    Returns the paren depth inside `(( ... ))` after the character at `index`.

    A `<<` inside arithmetic is a left shift, never a heredoc, so the blanker
    tracks the depth to keep `$((a<<b))` from swallowing the rest of the file.

    :param text: The whole shell file.
    :param index: Position of the character being consumed.
    :param depth: Open parens counted since the `((`; 0 outside arithmetic.
    :return: Depth after the character.
    """
    character = text[index]
    if character == "(":
        return depth + 1
    elif character == ")":
        return depth - 1
    else:
        return depth


def _logical_command_spans(
    code_lines: list[str],
) -> list[tuple[int, int]]:
    """
    Returns each run of lines joined by a trailing `\\`, `&&`, `||` or `|` into one command.

    :param code_lines: The file's lines with strings and comments blanked.
    :return: Tuples of (first line number, last line number).
    """
    spans: list[tuple[int, int]] = []
    start: int | None = None
    for index, line in enumerate(code_lines):
        if start is None:
            start = index + 1
        if not line.rstrip().endswith(LINE_CONTINUATIONS):
            spans.append((start, index + 1))
            start = None
    if start is not None:
        spans.append((start, len(code_lines)))
    return spans


def _declares_several_locals(
    code: str,
) -> bool:
    """
    Returns whether a `local` statement declares more than one name.

    :param code: One command with strings blanked (e.g. `local foo bar`).
    :return: True for `local a b` or `local a=1 b=2`.
    """
    stripped = code.strip()
    if not stripped.startswith("local "):
        return False
    names = 0
    for word in _top_level_words(text=stripped[len("local ") :]):
        if word.startswith("-"):
            continue
        else:
            names += 1
    return names > 1


def _top_level_words(
    text: str,
) -> list[str]:
    """
    Returns the whitespace-separated words of `text`, keeping `$( ... )` and `${ ... }` whole.

    :param text: Code with strings already blanked.
    :return: Words at nesting depth zero.
    """
    words: list[str] = []
    current: list[str] = []
    depth = 0
    for character in text:
        if character in "({":
            depth += 1
        elif character in ")}":
            depth -= 1
        if character.isspace() and depth == 0:
            if current:
                words.append("".join(current))
                current = []
        else:
            current.append(character)
    if current:
        words.append("".join(current))
    return words


def _remove_substitutions(
    code: str,
) -> str:
    """
    Returns `code` with every `$( ... )` and `<( ... )` body removed.

    A fallback chain inside a substitution (`x="$(a || b)"`) picks a value
    rather than branching, so it never counts as a one-liner.

    :param code: One command with strings blanked.
    :return: The command with substitution bodies emptied.
    """
    result: list[str] = []
    depth = 0
    index = 0
    while index < len(code):
        if code.startswith(("$(", "<("), index):
            depth += 1
            index += 2
            continue
        character = code[index]
        if depth > 0:
            if character == "(":
                depth += 1
            elif character == ")":
                depth -= 1
        else:
            result.append(character)
        index += 1
    return "".join(result)


def _is_and_or_one_liner(
    code: str,
) -> bool:
    """
    Returns whether a command uses `&&`/`||` as a stand-in for an `if`.

    :param code: One logical command with strings blanked.
    :return: True for `[[ -z x ]] && return` or `git fetch || echo "offline"`.
    """
    if CONDITION_KEYWORD.match(code):
        return False
    outside = _remove_substitutions(code=code)
    outside_tests = re.sub(r"\[\[.*?\]\]|\(\(.*?\)\)", "", outside)
    if "&&" not in outside_tests and "||" not in outside_tests:
        return False
    if TEST_HEAD.match(outside):
        return True
    for tail in outside_tests.split("||")[1:]:
        handler = re.split(r"&&|;|\|", tail)[0].strip()
        if not FAIL_FAST_TAIL.match(handler):
            return True
    return False


def _next_function_depth(
    code: str,
    depth: int,
) -> int:
    """
    Returns the brace depth inside functions after this command.

    :param code: One command with strings blanked.
    :param depth: Depth before the command; 0 means outside every function.
    :return: Depth after the command.
    """
    if depth == 0:
        return 0
    opens = len(re.findall(r"(?:^|\s)\{(?:\s|$)", code))
    closes = len(re.findall(r"(?:^|\s|;)\}(?:\s|;|$)", code))
    return max(0, depth + opens - closes)
