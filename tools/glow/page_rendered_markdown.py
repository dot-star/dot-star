#!/usr/bin/env python3
"""
Pages a markdown file rendered by `glow`, rendering again when the terminal's width changes.

`less` only redraws text already wrapped for the old width. This script stops
`less` on a resize, renders at the new width and reopens at the text that was
on top. `less` leaves its position behind as a mark in its history file.

    Usage:
        page_rendered_markdown.py <file>

    Example:
        page_rendered_markdown.py README.md
"""

import os
import re
import signal
import subprocess
import sys
import tempfile
from pathlib import Path
from types import FrameType

STYLE_FILE = Path(__file__).resolve().parent / "style.json"

# Match what changes with the width alone: colors, padding and table borders.
LAYOUT = re.compile(r"\x1b\[[0-9;]*m|[\s─│┼]+")

# Match the mark `less` leaves at its last position: screen line, then byte offset.
LAST_POSITION = re.compile(rb"^m ' \d+ (\d+) ", re.MULTILINE)

# Stand in for a terminal that reports no width.
FALLBACK_COLUMNS = 80

# Outlast the gap between two resize signals of one window drag.
# Let less finish its own redraw too; stopped midway, it saves no position.
RESIZE_SETTLE_SECONDS = 0.15


def count_text(rendered: bytes) -> int:
    """
    Counts the characters of `rendered` that stay the same at every width.

    :param rendered: Output of `glow`, or the start of it.
    :return: Number of characters left without the layout.
    """
    return len(LAYOUT.sub("", rendered.decode(errors="replace")))


def find_line_offset(
    rendered: bytes,
    text_count: int,
) -> int:
    """
    Finds the line holding the text that follows the first `text_count` characters.

    :param rendered: Output of `glow` at the new width.
    :param text_count: Characters above the wanted text, as `count_text` counts them.
    :return: Byte offset of that line's start, 0 when nothing sits above it.
    """
    if text_count == 0:
        return 0

    offset = 0
    seen = 0
    for line in rendered.splitlines(keepends=True):
        seen += count_text(rendered=line)
        if seen > text_count:
            return offset
        offset += len(line)
    return offset


def read_last_offset(history_file: Path) -> int | None:
    """
    Reads the byte offset `less` was showing at the top when it stopped.

    :param history_file: History file `less` ran with.
    :return: Byte offset, or None when `less` stopped before saving one.
    """
    if not history_file.exists():
        return None

    match = LAST_POSITION.search(history_file.read_bytes())
    if match is None:
        return None
    return int(match.group(1))


def read_columns() -> int:
    """Returns the terminal's current width."""
    columns = os.get_terminal_size(sys.stdout.fileno()).columns
    if columns == 0:
        return FALLBACK_COLUMNS
    return columns


def render(
    markdown_file: str,
    columns: int,
) -> bytes:
    """
    Renders a markdown file with `glow`.

    :param markdown_file: Path of the file to render.
    :param columns: Width to wrap at.
    :return: Rendered text, colors included.
    """
    # Close off stdin; glow otherwise reads it over the file.
    # Detach from the terminal; glow otherwise asks it for colors and waits on the reply.
    return subprocess.run(
        [
            "glow",
            f"--style={STYLE_FILE}",
            f"--width={columns}",
            markdown_file,
        ],
        check=True,
        start_new_session=True,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
    ).stdout


class ReflowingPager:
    """Shows one markdown file in `less`, reopening it when the width changes."""

    def __init__(
        self,
        markdown_file: str,
        work_dir: Path,
    ) -> None:
        """
        Prepares the files `less` reads and writes.

        :param markdown_file: Path of the file to show.
        :param work_dir: Scratch folder that outlives the pager.
        """
        self.markdown_file = markdown_file
        self.history_file = work_dir / "history"

        # Keep the file's own name, which less shows in its prompt.
        rendered_dir = work_dir / "rendered"
        rendered_dir.mkdir()
        self.rendered_file = rendered_dir / Path(markdown_file).name

        self.columns = 0
        self.is_outdated = False
        self.less: subprocess.Popen[bytes] | None = None

    def schedule_width_check(
        self,
        _signal_number: int,
        _frame: FrameType | None,
    ) -> None:
        """
        Checks the width once resizing pauses; each further resize restarts the wait.

        :param _signal_number: Unused; Python passes it to every signal handler.
        :param _frame: Unused; Python passes it to every signal handler.
        """
        signal.setitimer(signal.ITIMER_REAL, RESIZE_SETTLE_SECONDS)

    def stop_when_width_changed(
        self,
        _signal_number: int,
        _frame: FrameType | None,
    ) -> None:
        """
        Stops `less` when the text it shows was rendered for another width.

        :param _signal_number: Unused; Python passes it to every signal handler.
        :param _frame: Unused; Python passes it to every signal handler.
        """
        if self.less is None:
            return
        elif read_columns() == self.columns:
            return

        self.is_outdated = True
        self.less.terminate()

    def show(
        self,
        offset: int,
        is_reopened: bool,
    ) -> int:
        """
        Runs `less` over the rendered file until it exits.

        :param offset: Byte offset to open at.
        :param is_reopened: True keeps `less` open even when the text now fits the screen.
        :return: Exit status of `less`.
        """
        command = [
            "less",
            "--RAW-CONTROL-CHARS",
            "--no-lessopen",
            "--save-marks",
        ]
        if is_reopened:
            command.append(f"+{offset}P")
        else:
            command.append("--quit-if-one-screen")
        command.append(str(self.rendered_file))

        self.history_file.unlink(missing_ok=True)
        self.is_outdated = False
        self.less = subprocess.Popen(
            command,
            env={
                **os.environ,
                "LESSHISTFILE": str(self.history_file),
            },
        )

        # Catch a resize that landed between rendering and opening less.
        if read_columns() != self.columns:
            self.schedule_width_check(signal.SIGWINCH, None)

        status = self.less.wait()
        self.less = None
        return status

    def run(self) -> int:
        """Returns the exit status of `less` once the user quits it."""
        signal.signal(signal.SIGWINCH, self.schedule_width_check)
        signal.signal(signal.SIGALRM, self.stop_when_width_changed)

        text_count = 0
        is_reopened = False
        while True:
            self.columns = read_columns()
            rendered = render(markdown_file=self.markdown_file, columns=self.columns)
            self.rendered_file.write_bytes(rendered)
            offset = find_line_offset(rendered=rendered, text_count=text_count)

            status = self.show(offset=offset, is_reopened=is_reopened)
            if status == 0 or not self.is_outdated:
                return status

            # Keep the old count unless the user scrolled, so repeated resizes don't creep upward.
            last_offset = read_last_offset(history_file=self.history_file)
            if last_offset is not None and last_offset != offset:
                text_count = count_text(rendered=rendered[:last_offset])

            is_reopened = True


def ignore_interrupt(
    _signal_number: int,
    _frame: FrameType | None,
) -> None:
    """
    Leaves Ctrl-C to `less`, which stops a search with it.

    :param _signal_number: Unused; Python passes it to every signal handler.
    :param _frame: Unused; Python passes it to every signal handler.
    """


def main() -> int:
    """Returns the exit status of the pager, or of `glow` when it can't render the file."""
    signal.signal(signal.SIGINT, ignore_interrupt)
    with tempfile.TemporaryDirectory() as work_dir:
        pager = ReflowingPager(markdown_file=sys.argv[1], work_dir=Path(work_dir))
        try:
            return pager.run()
        except subprocess.CalledProcessError as error:
            return error.returncode


if __name__ == "__main__":
    sys.exit(main())
