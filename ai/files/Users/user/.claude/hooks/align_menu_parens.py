#!/usr/bin/env python3
"""
Pad a drafted bracket menu so every option's parenthetical opens in one column.

Reads the draft on stdin and prints it back with only the spaces before each
`(` changed. Widths come from `check_output_style_rules`, the module the Stop
hook checks with, so a menu printed here always passes the alignment rule.

Top-level rows and tree rows (`├─ [c1]`) each align among themselves. An
unbracketed label row (`⚡ now`) joins the top-level column.

Usage:
    align_menu_parens.py < draft.txt

Example:
    align_menu_parens.py <<'EOF'
      ⚡ **`[n]ow`** (do it now)
      📋 **`[b]ank`** (bank it)
    EOF
"""

import sys

from check_output_style_rules import TREE_GLYPHS
from check_output_style_rules import display_width
from check_output_style_rules import group_menu_lines
from check_output_style_rules import parse_row


def rendered_width(head: str) -> int:
    """
    Returns the terminal cells a row's head takes once markdown renders.

    :param head: Row text up to its padding (e.g. "  ⚡ **`[n]ow`**").
    :return: Cell count with the bold markers and backticks dropped.
    """
    return display_width(text=head.replace("**", "").replace("`", ""))


def align_rows(
    lines: list[str],
    indexes: list[int],
) -> None:
    """
    Repads one menu's rows in place, top-level and tree rows each to their own column.

    :param lines: Every line of the draft, edited in place.
    :param indexes: Indexes of the lines that belong to this menu.
    """
    for is_tree in (False, True):
        rows: list[tuple[int, str, str]] = []
        for index in indexes:
            parsed = parse_row(line=lines[index])
            if parsed is None:
                continue

            head, _, tail = parsed
            if not tail.startswith("("):
                continue
            elif any(glyph in head for glyph in TREE_GLYPHS) != is_tree:
                continue

            rows.append((index, head, tail))
        if not rows:
            continue

        column = max(rendered_width(head=head) for _, head, _ in rows) + 1
        for index, head, tail in rows:
            lines[index] = head + " " * (column - rendered_width(head=head)) + tail


def align_menu_parens(text: str) -> str:
    """
    Returns the draft with each menu's parentheticals lined up.

    :param text: Drafted reply or menu.
    :return: The same text with only the padding before each `(` changed.
    """
    lines = text.split("\n")
    for menu in group_menu_lines(lines=lines):
        align_rows(lines=lines, indexes=menu)
    return "\n".join(lines)


def main() -> None:
    """Prints stdin with its menus aligned."""
    sys.stdout.write(align_menu_parens(text=sys.stdin.read()))


if __name__ == "__main__":
    main()
