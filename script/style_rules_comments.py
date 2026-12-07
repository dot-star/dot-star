"""
Check full-line `#` comments in shell and Python against `ai/contexts/code-style.md`.

Import-only (no shebang, not executable): `check_changed_lines_style.py` runs it.

- Put a blank line above a comment unless it opens a block or the file.
- Cap a comment block's prose at about 30 words; past that it explains the
  domain rather than the line, and belongs in a doc or commit body.
"""

import io
import re
import tokenize

from style_rules_findings import Finding
from style_rules_shell import FUNCTION_OPENER
from style_rules_shell import blank_strings_comments_and_heredocs

GAP_RULE = "comment-blank-line-above"
CAP_RULE = "comment-word-cap"

# Allow the slack "about 30 words" leaves, so a 32-word block that reads fine stays quiet.
WORD_CAP = 36

# Match an arm keyword the comment heads, where a blank line would split the chain.
CHAIN_ARMS = re.compile(r"^\s*(?:elif|else|except|finally)\b")

# Match the footer `script/install.sh` closes each managed rc-file block with; it rewrites the block verbatim, so a blank above would churn.
MANAGED_BLOCK_FOOTER = re.compile(r"^\s*# End dot-star .+\.$")

# Match the end of a line that opens a block or a bracketed list, where a comment may sit flush.
BLOCK_OPENERS = {
    "python": re.compile(r"(?:[:(\[{,\\]|\bpass|\"\"\")$"),
    "shell": re.compile(
        r"(?:[{(\\,]|(?:^|;\s*)(?:then|do)|^else|^case\b.*\bin|;;|\|\||&&|\|)$"
        # Match a `case` arm's pattern line (`foo|bar)`), which has no `(` of its own.
        r"|^[^(]*\)$"
    ),
}


def find_comment_violations(
    lines: list[str],
    language: str,
) -> list[Finding]:
    """
    Returns every comment finding in a shell or Python file.

    :param lines: The file's lines, without trailing newlines.
    :param language: Which opener set applies (e.g. "shell", "python").
    :return: Findings ordered by line.
    """
    comment_lines = _find_comment_lines(lines=lines, language=language)
    bracketed_lines = _find_bracketed_python_lines(lines=lines) if language == "python" else set()
    findings: list[Finding] = []
    for block_start, block_end in _comment_blocks(lines=lines, comment_lines=comment_lines):
        if _is_file_header(lines=lines, block_start=block_start):
            continue
        previous = lines[block_start - 2].strip() if block_start >= 2 else ""
        following = lines[block_end] if block_end < len(lines) else ""
        if block_start in bracketed_lines:
            # Let a comment sit flush above the list item or string piece it explains, per the config-list rule.
            pass
        elif MANAGED_BLOCK_FOOTER.match(lines[block_start - 1]):
            pass
        elif previous and not BLOCK_OPENERS[language].search(previous) and not CHAIN_ARMS.match(following):
            findings.append(
                Finding(
                    rule=GAP_RULE,
                    first_line=block_start - 1,
                    last_line=block_start,
                    message="add a blank line above this comment so it heads the lines below it",
                )
            )
        words = _count_prose_words(lines=lines[block_start - 1 : block_end])
        if language == "shell" and _documents_a_function(lines=lines, block_start=block_start):
            continue
        elif words > WORD_CAP:
            findings.append(
                Finding(
                    rule=CAP_RULE,
                    first_line=block_start,
                    last_line=block_end,
                    message=f"comment runs {words} words; keep it near 30 and move the rest to a doc or commit body",
                )
            )
    return findings


def _documents_a_function(
    lines: list[str],
    block_start: int,
) -> bool:
    """
    Returns whether a shell comment block opens a function body, where it documents the function like a docstring.

    :param lines: The file's lines.
    :param block_start: Line number the block starts on.
    :return: True under `name() {`, `function name {`, or a lone `{` under the opener.
    """
    previous = lines[block_start - 2] if block_start >= 2 else ""
    before_previous = lines[block_start - 3] if block_start >= 3 else ""
    if FUNCTION_OPENER.match(previous):
        return True
    return previous.strip() == "{" and FUNCTION_OPENER.match(before_previous) is not None


def _find_comment_lines(
    lines: list[str],
    language: str,
) -> set[int]:
    """
    Returns the line numbers holding nothing but a comment, a shebang excluded.

    A `#` line inside a string, a heredoc or a docstring (an embedded awk or jq
    program) isn't a comment of the file's own language, so it's left out.

    :param lines: The file's lines.
    :param language: Which parser finds the comments (e.g. "shell", "python").
    :return: 1-based line numbers.
    """
    comment_lines: set[int] = set()
    if language == "python":
        try:
            tokens = list(tokenize.generate_tokens(io.StringIO("\n".join(lines) + "\n").readline))
        except (tokenize.TokenError, SyntaxError):
            return comment_lines
        for token in tokens:
            line_number = token.start[0]
            if token.type == tokenize.COMMENT and lines[line_number - 1].lstrip().startswith("#"):
                comment_lines.add(line_number)
    else:
        code = blank_strings_comments_and_heredocs(text="\n".join(lines), keep_comments=True)
        for index, line in enumerate(code.split("\n")):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                comment_lines.add(index + 1)
    if lines and lines[0].startswith("#!"):
        comment_lines.discard(1)
    return comment_lines


def _find_bracketed_python_lines(
    lines: list[str],
) -> set[int]:
    """
    Returns the Python line numbers that sit inside an open `(`, `[` or `{`.

    :param lines: The file's lines.
    :return: 1-based line numbers whose start falls inside a bracket pair.
    """
    bracketed: set[int] = set()
    try:
        tokens = list(tokenize.generate_tokens(io.StringIO("\n".join(lines) + "\n").readline))
    except (tokenize.TokenError, SyntaxError):
        return bracketed
    depth = 0
    for token in tokens:
        if depth > 0:
            bracketed.add(token.start[0])
        if token.type == tokenize.OP and token.string in "([{":
            depth += 1
        elif token.type == tokenize.OP and token.string in ")]}":
            depth -= 1
    return bracketed


def _comment_blocks(
    lines: list[str],
    comment_lines: set[int],
) -> list[tuple[int, int]]:
    """
    Returns each run of consecutive full-line comments at one indent.

    :param lines: The file's lines.
    :param comment_lines: Line numbers holding only a comment.
    :return: Tuples of (first line number, last line number).
    """
    blocks: list[tuple[int, int]] = []
    start: int | None = None
    indent = ""
    for index, line in enumerate(lines):
        line_number = index + 1
        line_indent = line[: len(line) - len(line.lstrip())]
        is_comment = line_number in comment_lines
        if is_comment and start is not None and line_indent == indent:
            continue
        if start is not None:
            blocks.append((start, line_number - 1))
            start = None
        if is_comment:
            start = line_number
            indent = line_indent
    if start is not None:
        blocks.append((start, len(lines)))
    return blocks


def _is_file_header(
    lines: list[str],
    block_start: int,
) -> bool:
    """
    Returns whether the block opens the file, after any shebang and blank lines.

    :param lines: The file's lines.
    :param block_start: Line number the block starts on.
    :return: True when only a shebang or blank lines sit above the block.
    """
    for line in lines[: block_start - 1]:
        if line.strip() and not line.startswith("#!"):
            return False
    return True


def _count_prose_words(
    lines: list[str],
) -> int:
    """
    Returns the prose word count of a comment block, samples excluded.

    A sample line (indented past the comment's text, the one line after a
    lead-in ending in `:`, or commented-out code with no space after the `#`)
    is scanned rather than read, so it doesn't count.

    :param lines: The block's lines.
    :return: Words in the prose lines.
    """
    words = 0
    after_lead_in = False
    for line in lines:
        text = line.lstrip()[1:]
        is_sample = text.startswith("   ") or after_lead_in or _is_commented_out_code(text=text)
        after_lead_in = text.rstrip().endswith(":")
        if is_sample:
            continue
        words += len(text.split())
    return words


def _is_commented_out_code(
    text: str,
) -> bool:
    """
    Returns whether a comment line's text is commented-out code: it starts right after the `#`, with no space.

    :param text: The line's text after its `#`.
    :return: True for `#pushd() {`, False for `# Push the dir.` and an empty line.
    """
    if not text:
        return False
    else:
        return not text[0].isspace()
