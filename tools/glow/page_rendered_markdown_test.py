#!/usr/bin/env python3
"""
Tests for page_rendered_markdown: which text stays on top when the terminal's width changes.

The pager tests run the script and the real `less` under a pseudo-terminal, with
a stub `glow` that wraps numbered words so each screen row names its position.
"""

import fcntl
import os
import pty
import re
import select
import struct
import sys
import tempfile
import termios
import time
import unittest
from pathlib import Path

from page_rendered_markdown import count_text
from page_rendered_markdown import find_line_offset

SCRIPT = Path(__file__).resolve().parent / "page_rendered_markdown.py"
ROWS = 20
WORD = re.compile(r"w\d{4}")

# Match what less sends as it opens, so a redraw by the one it replaces is left out.
SCREEN_OPENED = b"\x1b[?1049h"

STUB_GLOW = """#!/usr/bin/env python3
import sys
import textwrap

width = int(sys.argv[2].removeprefix("--width="))
words = open(sys.argv[3]).read()
print(textwrap.fill(words, width=width))
"""


class FindLineOffsetTest(unittest.TestCase):
    """Test the `find_line_offset` function."""

    def test_finds_same_text_at_another_width(self) -> None:
        """Ensure find_line_offset returns the line holding the same word when the text is wrapped narrower."""
        wide = b"one two three\nfour five six\n"
        narrow = b"one two\nthree\nfour\nfive six\n"
        text_count = count_text(rendered=wide[: wide.index(b"four")])

        self.assertEqual(find_line_offset(rendered=narrow, text_count=text_count), narrow.index(b"four"))

    def test_ignores_colors_and_table_borders(self) -> None:
        """Ensure find_line_offset lands on the same row when colors and border lengths differ."""
        wide = "a   │ b\n────┼────\n\x1b[1mc\x1b[m   │ d\n".encode()
        narrow = "a │ b\n──┼──\nc │ d\n".encode()
        text_count = count_text(rendered=wide[: wide.index(b"\x1b")])

        self.assertEqual(find_line_offset(rendered=narrow, text_count=text_count), narrow.index(b"c"))


class ReflowingPagerTest(unittest.TestCase):
    """Test the `ReflowingPager` class under a pseudo-terminal."""

    def setUp(self) -> None:
        """Creates a stub `glow` and an empty scratch folder."""
        work_dir = tempfile.TemporaryDirectory()
        self.addCleanup(work_dir.cleanup)
        self.work_dir = Path(work_dir.name)

        stub_glow = self.work_dir / "glow"
        stub_glow.write_text(STUB_GLOW)
        stub_glow.chmod(0o755)

    def open_pager(
        self,
        word_count: int,
        columns: int,
    ) -> None:
        """
        Starts the script on a file of numbered words.

        :param word_count: Words to put in the file.
        :param columns: Width the terminal starts at.
        """
        words = []
        for number in range(word_count):
            words.append(f"w{number:04}")
        markdown_file = self.work_dir / "words.md"
        markdown_file.write_text(" ".join(words))

        self.pid, self.terminal = pty.fork()
        if self.pid == 0:
            # Wait for the parent to size the terminal.
            time.sleep(0.3)
            os.environ["PATH"] = f"{self.work_dir}:{os.environ['PATH']}"
            os.environ["TERM"] = "xterm-256color"
            os.environ.pop("LESS", None)
            os.execv(sys.executable, [sys.executable, str(SCRIPT), str(markdown_file)])
        self.resize(columns=columns)

    def resize(
        self,
        columns: int,
    ) -> None:
        """
        Changes the terminal's width.

        :param columns: New width.
        """
        fcntl.ioctl(self.terminal, termios.TIOCSWINSZ, struct.pack("HHHH", ROWS, columns, 0, 0))

    def read_words(self) -> list[str]:
        """Returns the words on screen once the terminal goes quiet, first to last."""
        output = b""
        timeout = 5.0
        while select.select([self.terminal], [], [], timeout)[0]:
            try:
                chunk = os.read(self.terminal, 65536)
            except OSError:
                break
            if not chunk:
                break
            output += chunk
            timeout = 1.0
        latest_screen = output.split(SCREEN_OPENED)[-1]
        return WORD.findall(latest_screen.decode(errors="replace"))

    def quit_pager(self) -> int:
        """Returns the script's exit status after pressing `q`."""
        os.write(self.terminal, b"q")
        self.read_words()
        _, status = os.waitpid(self.pid, 0)
        return os.waitstatus_to_exitcode(status)

    def test_rewraps_and_keeps_place(self) -> None:
        """Ensure ReflowingPager shows the same word on the top row when the width shrinks and grows back."""
        self.open_pager(word_count=2000, columns=101)
        self.read_words()
        os.write(self.terminal, b"30g")
        top_word = self.read_words()[0]

        self.resize(columns=41)
        narrow_words = self.read_words()
        self.resize(columns=101)
        wide_words = self.read_words()

        # Count on less filling every row but its prompt, six columns to a word.
        self.assertEqual(len(narrow_words), (ROWS - 1) * 7)
        self.assertIn(top_word, narrow_words[:7])
        self.assertIn(top_word, wide_words[:17])
        self.assertEqual(self.quit_pager(), 0)

    def test_stays_open_when_text_fits_after_resize(self) -> None:
        """Ensure ReflowingPager waits for `q` when a wider terminal fits the whole text."""
        self.open_pager(word_count=200, columns=41)
        self.read_words()
        self.resize(columns=161)

        self.assertEqual(len(self.read_words()), 200)
        self.assertEqual(os.waitpid(self.pid, os.WNOHANG), (0, 0))
        self.assertEqual(self.quit_pager(), 0)

    def test_exits_when_text_fits_one_screen(self) -> None:
        """Ensure ReflowingPager prints and exits without a key press when the text fits the screen."""
        self.open_pager(word_count=20, columns=101)

        self.assertEqual(len(self.read_words()), 20)
        _, status = os.waitpid(self.pid, 0)
        self.assertEqual(os.waitstatus_to_exitcode(status), 0)


if __name__ == "__main__":
    unittest.main()
