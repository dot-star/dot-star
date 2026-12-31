#!/usr/bin/env python3
"""
Pages a colored diff with each file's position added to its header rows.

Shows which file of how many is being read, with an arrow toward each side that
holds another file. Counts each commit's files on their own, so a log starts
over at every commit and shows up without waiting for the commits after it.
Leaves a lone file's header as is.

    Usage:
        <rendered diff> | page_diff_with_file_positions.py <pager> [<argument> ...]

    Example:
        git diff --color=always | delta --paging "never" | page_diff_with_file_positions.py ov --section-delimiter "^•"

    Output:
        •   1 of 3 ↓ src/bar.py:7:
        • ↑ 2 of 3 ↓ src/baz.py:42:
        • ↑ 3 of 3   src/foo.py:1:
"""

import contextlib
import io
import re
import signal
import subprocess
import sys
from collections.abc import Iterable
from collections.abc import Iterator

# Match only colored rows, since a commit message or a word diff can hold the
# same text uncolored.
COMMIT_HEADING = re.compile(r"\x1b\[33m(commit )?[0-9a-f]{7,64}\b")
DELTA_FILE_HEADING = re.compile(r"\x1b\[[0-9;]*m(added:|copied:|removed:|renamed:|Δ) ")
DELTA_HUNK_HEADER = re.compile(r"\x1b\[[0-9;]*m•(\x1b\[[0-9;]*m)* ")
GIT_FILE_HEADING = re.compile(r"\x1b\[[0-9;]*mdiff --(git|cc|combined) ")


def file_position(
    number: int,
    total: int,
) -> str:
    """
    Returns a file's place in the diff, with an arrow toward each neighbor.

    Blanks an arrow with no file to point at, so every path starts in the same column.

    :param number: Place of the file, counted from 1.
    :param total: Files in the diff.
    :return: The position (e.g. "↑ 2 of 3 ↓").
    """
    up = " "
    if number > 1:
        up = "↑"

    down = " "
    if number < total:
        down = "↓"

    return f"{up} {number:>{len(str(total))}} of {total} {down}"


def add_positions(lines: list[str]) -> Iterator[str]:
    """
    Yields one commit's diff with each header row numbered by file.

    :param lines: The diff's lines, from its first file heading on.
    """
    total = 0
    for line in lines:
        if DELTA_FILE_HEADING.match(line):
            total += 1
        elif GIT_FILE_HEADING.match(line):
            total += 1

    number = 0
    for line in lines:
        header = None
        if DELTA_FILE_HEADING.match(line):
            number += 1
        elif GIT_FILE_HEADING.match(line):
            number += 1
            header = GIT_FILE_HEADING.match(line)
        else:
            header = DELTA_HUNK_HEADER.match(line)

        if header is None:
            yield line
        elif total == 1:
            yield line
        else:
            position = file_position(number=number, total=total)
            yield f"{header.group()}{position} {line[header.end() :]}"


def number_files(lines: Iterable[str]) -> Iterator[str]:
    """
    Yields a rendered diff or log with each header row numbered by file.

    Holds lines back only from a commit's first file on, since the total needs
    its last one.

    :param lines: Lines as `delta` or the word diff renders them, colors included.
    """
    held: list[str] = []
    for line in lines:
        if COMMIT_HEADING.match(line):
            yield from add_positions(lines=held)
            held = []
            yield line
        elif held:
            held.append(line)
        elif DELTA_FILE_HEADING.match(line):
            held.append(line)
        elif GIT_FILE_HEADING.match(line):
            held.append(line)
        else:
            yield line
    yield from add_positions(lines=held)


def main() -> int:
    """
    Feeds the numbered diff on stdin to the pager named on the command line.

    :return: The pager's exit code.
    """
    pager = subprocess.Popen(args=sys.argv[1:], stdin=subprocess.PIPE)
    assert pager.stdin is not None

    # Leave Ctrl + C to the pager, which uses it to cancel a search.
    signal.signal(signal.SIGINT, signal.SIG_IGN)

    # Pass through bytes that aren't UTF-8 and carriage returns untouched.
    stdin = io.TextIOWrapper(buffer=sys.stdin.buffer, encoding="utf-8", errors="surrogateescape", newline="\n")
    try:
        for line in number_files(lines=stdin):
            pager.stdin.write(line.encode(encoding="utf-8", errors="surrogateescape"))
        pager.stdin.close()
    except BrokenPipeError:
        # Drop what a pager that quit early left unread, or Python retries it on exit and prints an error.
        with contextlib.suppress(BrokenPipeError):
            pager.stdin.close()
    return pager.wait()


if __name__ == "__main__":
    sys.exit(main())
