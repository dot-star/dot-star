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

import re
import sys

from check_output_style_rules import MENU_OPTION_RE
from check_output_style_rules import TREE_GLYPHS
from check_output_style_rules import display_width

# Match an indented row naming its job in one plain word (`⚡ now`), with or without a parenthetical.
LABEL_ROW_RE = re.compile(r"^(?P<lead>\s+(?P<glyph>\S+) )(?P<word>[a-z]+)(?P<pad> *)(?P<tail>\(.*)?$")

# Name the cells an emoji takes; a bullet marker (`-`, `•`) takes fewer, so a list item never reads as a label row.
EMOJI_CELLS = 2


def parse_row(line: str) -> tuple[str, str, str] | None:
    """
    Returns a menu row split into the text before its padding, the padding and the rest.

    :param line: One line of the draft.
    :return: `(head, pad, tail)` for a bracketed option or label row, else None.
    """
    option = MENU_OPTION_RE.match(line)
    if option:
        head = line[: option.start("pad")]
        return head, option.group("pad"), option.group("tail")

    label = LABEL_ROW_RE.match(line)
    if label is None:
        return None
    elif display_width(text=label.group("glyph")) != EMOJI_CELLS:
        return None

    head = line[: label.start("pad")]
    return head, label.group("pad"), label.group("tail") or ""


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


def group_menu_lines(lines: list[str]) -> list[list[int]]:
    """
    Returns the indexes of each menu's lines.

    A menu is a run of consecutive rows; a blank or prose line ends it, while a
    tree line or an emoji label row keeps it open. The Stop hook ends a menu at
    a label row instead.

    :param lines: Every line of the draft.
    :return: One list of line indexes per menu, in draft order.
    """
    menus: list[list[int]] = []
    menu: list[int] = []
    for index, line in enumerate(lines):
        if parse_row(line=line) is not None:
            menu.append(index)
        elif menu and line.strip() and any(glyph in line for glyph in TREE_GLYPHS):
            menu.append(index)
        elif menu:
            menus.append(menu)
            menu = []
    if menu:
        menus.append(menu)
    return menus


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
