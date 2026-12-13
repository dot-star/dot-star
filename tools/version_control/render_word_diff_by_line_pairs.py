#!/usr/bin/env python3
"""
Renders a plain unified diff as a word diff that keeps every line break.

Git's own word diff takes all spacing from the new side, so a line removed
whole loses its line break and glues onto the next line. Here each removed line
pairs with its most similar added line inside a change block: a pair shows only
its changed words colored, and an unpaired line shows whole in its side's color.
Reads the diff on stdin (generated with `--color=never`) and writes stdout.

    Usage:
        git diff --color=never | render_word_diff_by_line_pairs.py --old-color <hex> --new-color <hex>

    Example:
        git log --max-count=1 --patch --color=never | render_word_diff_by_line_pairs.py --old-color "#800000" --new-color "#008000" | less --RAW-CONTROL-CHARS
"""

import argparse
import difflib
import io
import re
import signal
import sys
from collections.abc import Iterable

# Split identifiers into whole words and keep each space run and punctuation
# mark as its own token, so `match.` changing to `match!` colors only the mark.
TOKEN_PATTERN = re.compile(r"[A-Za-z0-9_]+|\s+|[^\sA-Za-z0-9_]")

# Pair two lines only when this share of their tokens matches: below it the
# lines are unrelated and read better shown whole than as a patchwork of words.
PAIR_RATIO = 0.4

RESET = "\033[m"
COMMIT_COLOR = "\033[33m"
HUNK_COLOR = "\033[36m"
META_COLOR = "\033[34m"

FILE_HEADER_PREFIXES = (
    "diff --git",
    "index ",
    "--- ",
    "+++ ",
)


def background(hex_color: str) -> str:
    """
    Returns the truecolor background escape for a hex color.

    :param hex_color: Color as `#rrggbb` (e.g. "#800000").
    :return: Escape sequence that sets the background to the color.
    """
    red = int(hex_color[1:3], 16)
    green = int(hex_color[3:5], 16)
    blue = int(hex_color[5:7], 16)
    return f"\033[48;2;{red};{green};{blue}m"


def paint(
    text: str,
    color: str,
) -> str:
    """
    Returns the text wrapped in a color, or nothing for empty text.

    :param text: Text to color.
    :param color: Escape sequence that opens the color.
    :return: Colored text, so an empty change adds no stray escapes.
    """
    if not text:
        return ""
    return f"{color}{text}{RESET}"


def similarity(
    old: str,
    new: str,
) -> float:
    """
    Returns the share of tokens two lines have in common.

    :param old: Removed line.
    :param new: Added line.
    :return: Ratio from 0 (nothing shared) to 1 (identical).
    """
    matcher = difflib.SequenceMatcher(
        None,
        TOKEN_PATTERN.findall(old),
        TOKEN_PATTERN.findall(new),
        autojunk=False,
    )
    return matcher.ratio()


def pair_lines(
    removed: list[str],
    added: list[str],
) -> list[tuple[str | None, str | None]]:
    """
    Aligns a change block's removed and added lines, keeping their order.

    Pairs the lines that maximize total similarity, so a block that drops one
    line and renumbers the rest pairs each renumbered line with its old self
    rather than with whatever sits at the same position.

    :param removed: Removed lines of the block, without their `-` marker.
    :param added: Added lines of the block, without their `+` marker.
    :return: Rows in display order: a pair, a removed line alone (added side
        `None`) or an added line alone (removed side `None`).
    """
    ratios = [[similarity(old=old, new=new) for new in added] for old in removed]

    # Score each suffix of the two lists by the best total similarity it can reach.
    best = [[0.0] * (len(added) + 1) for _ in range(len(removed) + 1)]
    for i in range(len(removed) - 1, -1, -1):
        for j in range(len(added) - 1, -1, -1):
            options = [best[i + 1][j], best[i][j + 1]]
            if ratios[i][j] >= PAIR_RATIO:
                options.append(best[i + 1][j + 1] + ratios[i][j])
            best[i][j] = max(options)

    rows: list[tuple[str | None, str | None]] = []
    i = 0
    j = 0
    while i < len(removed) and j < len(added):
        pairs_here = ratios[i][j] >= PAIR_RATIO and best[i][j] == best[i + 1][j + 1] + ratios[i][j]
        if pairs_here:
            rows.append((removed[i], added[j]))
            i += 1
            j += 1
        elif best[i][j] == best[i + 1][j]:
            rows.append((removed[i], None))
            i += 1
        else:
            rows.append((None, added[j]))
            j += 1
    rows.extend((old, None) for old in removed[i:])
    rows.extend((None, new) for new in added[j:])
    return rows


def render_pair(
    old: str,
    new: str,
    old_color: str,
    new_color: str,
) -> str:
    """
    Renders a removed and added line as one line with only changed words colored.

    :param old: Removed line.
    :param new: Added line.
    :param old_color: Escape sequence for removed words.
    :param new_color: Escape sequence for added words.
    :return: The new line with removed words spliced in before their replacements.
    """
    old_tokens = TOKEN_PATTERN.findall(old)
    new_tokens = TOKEN_PATTERN.findall(new)
    matcher = difflib.SequenceMatcher(None, old_tokens, new_tokens, autojunk=False)
    parts: list[str] = []
    for tag, old_start, old_end, new_start, new_end in matcher.get_opcodes():
        old_text = "".join(old_tokens[old_start:old_end])
        new_text = "".join(new_tokens[new_start:new_end])
        if tag == "equal":
            parts.append(new_text)
        else:
            parts.append(paint(text=old_text, color=old_color))
            parts.append(paint(text=new_text, color=new_color))
    return "".join(parts)


def render_block(
    removed: list[str],
    added: list[str],
    old_color: str,
    new_color: str,
) -> list[str]:
    """
    Renders one change block, one output line per paired or unpaired line.

    :param removed: Removed lines of the block, without their `-` marker.
    :param added: Added lines of the block, without their `+` marker.
    :param old_color: Escape sequence for removed text.
    :param new_color: Escape sequence for added text.
    :return: Rendered lines.
    """
    lines: list[str] = []
    for old, new in pair_lines(removed=removed, added=added):
        if old is not None and new is not None:
            lines.append(render_pair(old=old, new=new, old_color=old_color, new_color=new_color))
        elif old is not None:
            lines.append(paint(text=old, color=old_color))
        elif new is not None:
            lines.append(paint(text=new, color=new_color))
    return lines


def render_diff(
    diff_lines: Iterable[str],
    old_color: str,
    new_color: str,
) -> list[str]:
    """
    Renders a plain unified diff as a line-preserving word diff.

    Drops each hunk line's leading marker column, as git's word diff does, and
    colors commit and file headers the way git's default palette would.

    :param diff_lines: Lines of a `--color=never` diff, without newlines.
    :param old_color: Escape sequence for removed text.
    :param new_color: Escape sequence for added text.
    :return: Rendered lines.
    """
    output: list[str] = []
    removed: list[str] = []
    added: list[str] = []
    in_hunk = False

    def flush() -> None:
        output.extend(render_block(removed=removed, added=added, old_color=old_color, new_color=new_color))
        removed.clear()
        added.clear()

    for line in diff_lines:
        if in_hunk and line.startswith("-"):
            # Close the block on a removed line that follows added ones.
            if added:
                flush()
            removed.append(line[1:])
            continue
        elif in_hunk and line.startswith("+"):
            added.append(line[1:])
            continue

        flush()
        if line.startswith("@@"):
            in_hunk = True
            output.append(paint(text=line, color=HUNK_COLOR))
        elif in_hunk and line.startswith(" "):
            output.append(line[1:])
        elif in_hunk and line.startswith("\\"):
            output.append(line)
        elif line.startswith("commit "):
            in_hunk = False
            output.append(paint(text=line, color=COMMIT_COLOR))
        elif line.startswith(FILE_HEADER_PREFIXES):
            in_hunk = False
            output.append(paint(text=line, color=META_COLOR))
        else:
            in_hunk = False
            output.append(line)
    flush()
    return output


def main() -> None:
    """Renders the diff on stdin to stdout."""
    parser = argparse.ArgumentParser(description="Render a plain diff as a line-preserving word diff.")
    parser.add_argument("--old-color", required=True, help='Removed text background as #rrggbb (e.g. "#800000").')
    parser.add_argument("--new-color", required=True, help='Added text background as #rrggbb (e.g. "#008000").')
    args = parser.parse_args()

    # Exit quietly when the pager quits before reading everything.
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)

    # Pass through bytes that aren't UTF-8 (e.g. a Latin-1 file in a diff) untouched.
    stdin = io.TextIOWrapper(buffer=sys.stdin.buffer, encoding="utf-8", errors="surrogateescape")
    stdout = io.TextIOWrapper(buffer=sys.stdout.buffer, encoding="utf-8", errors="surrogateescape")

    diff_lines = (line.removesuffix("\n") for line in stdin)
    rendered = render_diff(
        diff_lines=diff_lines,
        old_color=background(hex_color=args.old_color),
        new_color=background(hex_color=args.new_color),
    )
    for line in rendered:
        stdout.write(line + "\n")
    stdout.flush()


if __name__ == "__main__":
    main()
