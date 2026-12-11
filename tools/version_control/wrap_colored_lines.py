#!/usr/bin/env python3
"""
Wraps colored text to the terminal's width, keeping each row's colors.

Feeds a pager that can't wrap on its own: `less` cuts long lines off while
`--header` pins a banner. A row broken inside a highlighted span ends with a
reset and the next row reopens the span's colors, so the highlight carries
across the break. Reads stdin and writes stdout; passes the text through
unchanged when there's no terminal to measure.

    Usage:
        <command> | wrap_colored_lines.py

    Example:
        git log --max-count=1 --patch --color=always | wrap_colored_lines.py | less --RAW-CONTROL-CHARS
"""

import io
import os
import re
import signal
import sys
import unicodedata

ESCAPE_SEQUENCE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
RESET_SEQUENCES = (
    "\x1b[m",
    "\x1b[0m",
)
RESET = "\x1b[0m"

# Match the tab stops less expands to by default.
TAB_STOP = 8


def character_width(character: str) -> int:
    """
    Returns the columns a character takes on the terminal.

    :param character: One printable character (e.g. "a", "漢").
    :return: 0 for a combining mark, 2 for a wide character, else 1.
    """
    east_asian_width = unicodedata.east_asian_width(character)
    if unicodedata.combining(character):
        return 0
    elif east_asian_width == "W":
        return 2
    elif east_asian_width == "F":
        return 2
    return 1


def wrap_line(
    line: str,
    width: int,
) -> list[str]:
    """
    Breaks one line into rows no wider than the terminal.

    Escape sequences take no columns. Color sequences since the last reset
    stay open across a break: the row ends with a reset and the next row
    starts by replaying them.

    :param line: The line without its trailing newline, colors included.
    :param width: Terminal columns each row may fill (e.g. 120).
    :return: The rows, each without a trailing newline.
    """
    rows: list[str] = []
    open_styles: list[str] = []
    row = ""
    column = 0
    position = 0
    while position < len(line):
        escape = ESCAPE_SEQUENCE.match(line, position)
        if escape is not None:
            sequence = escape.group()
            position = escape.end()
            row += sequence
            if sequence in RESET_SEQUENCES:
                open_styles = []
            elif sequence.endswith("m"):
                open_styles.append(sequence)
            continue

        character = line[position]
        position += 1
        if character == "\t":
            advance = TAB_STOP - column % TAB_STOP
        else:
            advance = character_width(character=character)

        if column > 0 and column + advance > width:
            if open_styles:
                row += RESET
            rows.append(row)
            row = "".join(open_styles)
            column = 0
            if character == "\t":
                advance = TAB_STOP

        row += character
        column += advance

    rows.append(row)
    return rows


def terminal_width() -> int | None:
    """
    Returns the width of the terminal the user is reading from.

    Asks `/dev/tty` rather than stdout, since stdout is the pipe into the pager.

    :return: The width in columns, or None when there's no terminal.
    """
    try:
        terminal = os.open("/dev/tty", os.O_RDONLY)
    except OSError:
        return None
    try:
        return os.get_terminal_size(terminal).columns
    except OSError:
        return None
    finally:
        os.close(terminal)


def main() -> None:
    """Wraps each line of stdin to the terminal's width."""

    # Exit quietly when the pager quits before reading everything.
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)

    # Pass through bytes that aren't UTF-8 (e.g. a Latin-1 file in a diff) untouched.
    stdin = io.TextIOWrapper(buffer=sys.stdin.buffer, encoding="utf-8", errors="surrogateescape")
    stdout = io.TextIOWrapper(buffer=sys.stdout.buffer, encoding="utf-8", errors="surrogateescape")

    width = terminal_width()
    for line in stdin:
        if width is None:
            stdout.write(line)
            continue

        content = line.removesuffix("\n")
        newline = line[len(content) :]
        rows = wrap_line(line=content, width=width)
        stdout.write("\n".join(rows) + newline)
    stdout.flush()


if __name__ == "__main__":
    main()
