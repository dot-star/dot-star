#!/usr/bin/env python3
"""
Tests for align_menu_parens: drafted menus come back padded to one column.

Checks every result against `find_text_hits`, the Stop hook's own rule set,
so the helper and the hook can't drift apart on what aligned means.
"""

import os
import subprocess
import sys
import unittest

from align_menu_parens import align_menu_parens
from check_output_style_rules import find_text_hits

SCRIPT_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "align_menu_parens.py")


def as_text(rows: list[str]) -> str:
    """
    Returns rows as one text, each ending in a newline.

    :param rows: Lines of a sample reply, one per entry.
    :return: The rows joined, a newline after each.
    """
    return "".join(f"{row}\n" for row in rows)


def is_misaligned(text: str) -> bool:
    """
    Returns whether the Stop hook flags the text's menu parentheticals.

    :param text: Menu text as a reply would carry it.
    :return: True when `menu_paren_misaligned` fires.
    """
    return any(hit.rule == "menu_paren_misaligned" for hit in find_text_hits(text=text))


class AlignMenuParensTest(unittest.TestCase):
    """Test the `align_menu_parens` function."""

    def test_pads_ragged_menu_to_one_column(self) -> None:
        """Ensure align_menu_parens pads a menu copied with another menu's spacing until the hook passes it."""
        ragged = as_text(
            rows=[
                "  ⚡ **`[n]ow`**     (do it now)",
                "  🔧 **`[i]mplement`** (fix the cause)",
                "  📋 **`[b]ank`**    (bank it)",
                "  ☕ **`[d]iscuss`** (talk first)",
            ],
        )
        self.assertTrue(is_misaligned(text=ragged))
        aligned = align_menu_parens(text=ragged)
        self.assertEqual(
            aligned,
            as_text(
                rows=[
                    "  ⚡ **`[n]ow`**       (do it now)",
                    "  🔧 **`[i]mplement`** (fix the cause)",
                    "  📋 **`[b]ank`**      (bank it)",
                    "  ☕ **`[d]iscuss`**   (talk first)",
                ],
            ),
        )
        self.assertFalse(is_misaligned(text=aligned))

    def test_aligns_tree_rows_apart_from_top_level_rows(self) -> None:
        """Ensure align_menu_parens gives tree rows their own column and joins a label row to the top level."""
        ragged = as_text(
            rows=[
                "  🔧 implement (fix the cause)",
                "     ├─ **`[i1]`** (one way)",
                "     └─ **`[i22]`** (another way)",
                "  📋 **`[b]ank`** (bank it)",
            ],
        )
        aligned = align_menu_parens(text=ragged)
        self.assertEqual(
            aligned,
            as_text(
                rows=[
                    "  🔧 implement (fix the cause)",
                    "     ├─ **`[i1]`**  (one way)",
                    "     └─ **`[i22]`** (another way)",
                    "  📋 **`[b]ank`**    (bank it)",
                ],
            ),
        )
        self.assertFalse(is_misaligned(text=aligned))

    def test_leaves_prose_and_separate_menus_alone(self) -> None:
        """Ensure align_menu_parens aligns each menu on its own and keeps prose lines as they are."""
        text = as_text(
            rows=[
                "Intro line (with a paren).",
                "  ⚡ **`[n]ow`** (do it)",
                "  ☕ **`[d]iscuss`** (talk)",
                "",
                "  📋 **`[b]ank`** (bank it)",
                "",
            ],
        )
        self.assertEqual(
            align_menu_parens(text=text),
            as_text(
                rows=[
                    "Intro line (with a paren).",
                    "  ⚡ **`[n]ow`**     (do it)",
                    "  ☕ **`[d]iscuss`** (talk)",
                    "",
                    "  📋 **`[b]ank`** (bank it)",
                    "",
                ],
            ),
        )

    def test_leaves_bullets_alone(self) -> None:
        """Ensure align_menu_parens keeps an indented bullet's spacing when its marker isn't an emoji."""
        text = as_text(
            rows=[
                "  - foo   (bar)",
                "  • baz   (qux)",
            ],
        )
        self.assertEqual(align_menu_parens(text=text), text)

    def test_script_aligns_stdin(self) -> None:
        """Ensure the script prints stdin back with its menu aligned."""
        result = subprocess.run(
            [sys.executable, SCRIPT_PATH],
            input="  ⚡ **`[n]ow`** (do it)\n  ☕ **`[d]iscuss`** (talk)\n",
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(result.stdout, "  ⚡ **`[n]ow`**     (do it)\n  ☕ **`[d]iscuss`** (talk)\n")


if __name__ == "__main__":
    unittest.main()
