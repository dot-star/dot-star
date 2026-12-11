#!/usr/bin/env python3
"""Tests for wrap_colored_lines: where rows break and which colors carry across."""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from wrap_colored_lines import wrap_line

GREEN = "\x1b[42m"
RED = "\x1b[41m"
RESET = "\x1b[0m"


class WrapLineTest(unittest.TestCase):
    """Test the `wrap_line` function."""

    def test_short_line_stays_whole(self) -> None:
        """Ensure wrap_line returns one row when the line fits the width."""
        self.assertEqual(wrap_line(line="abc", width=5), ["abc"])

    def test_line_exactly_width_stays_whole(self) -> None:
        """Ensure wrap_line returns one row when the line fills the width exactly."""
        self.assertEqual(wrap_line(line="abcde", width=5), ["abcde"])

    def test_long_plain_line_breaks_at_width(self) -> None:
        """Ensure wrap_line breaks a plain line into rows of the width."""
        self.assertEqual(wrap_line(line="abcdefghij", width=4), ["abcd", "efgh", "ij"])

    def test_escape_sequences_take_no_columns(self) -> None:
        """Ensure wrap_line keeps a colored line whole when its text fits."""
        line = f"{GREEN}abc{RESET}de"
        self.assertEqual(wrap_line(line=line, width=5), [line])

    def test_open_color_carries_across_break(self) -> None:
        """Ensure wrap_line resets and reopens a color a break lands inside."""
        line = f"{GREEN}abcdef{RESET}"
        self.assertEqual(
            wrap_line(line=line, width=4),
            [
                f"{GREEN}abcd{RESET}",
                f"{GREEN}ef{RESET}",
            ],
        )

    def test_closed_color_stays_closed_after_break(self) -> None:
        """Ensure wrap_line reopens no color when the break follows a reset."""
        line = f"{RED}ab{RESET}cdef"
        self.assertEqual(wrap_line(line=line, width=4), [f"{RED}ab{RESET}cd", "ef"])

    def test_wide_character_moves_to_next_row(self) -> None:
        """Ensure wrap_line moves a wide character that would overflow the row."""
        self.assertEqual(wrap_line(line="abc漢", width=4), ["abc", "漢"])

    def test_tab_advances_to_next_stop(self) -> None:
        """Ensure wrap_line counts a tab up to the next tab stop."""
        self.assertEqual(wrap_line(line="a\tb", width=8), ["a\t", "b"])

    def test_empty_line_stays_one_empty_row(self) -> None:
        """Ensure wrap_line returns one empty row for an empty line."""
        self.assertEqual(wrap_line(line="", width=4), [""])


if __name__ == "__main__":
    unittest.main()
