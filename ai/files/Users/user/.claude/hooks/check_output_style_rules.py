"""
Decide which `~/.claude/CLAUDE.md` Output rules a reply breaks, for `check_output_style.py`.

Import-only (no shebang, not executable): the hook reads the payload and the
transcript, then hands plain values here, so every rule stays a pure function
its tests can call directly.

Each rule carries a mode. A `block` rule stops the reply and sends it back for
a fix; a `report` rule only logs its hits, for a rule whose false alarms would
cost more than the slips it catches.
"""

import re
import unicodedata
from collections.abc import Iterable
from collections.abc import Mapping
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any

BLOCK = "block"
REPORT = "report"


@dataclass(frozen=True)
class Hit:
    """One rule broken once, with the text that broke it."""

    rule: str
    snippet: str


# Describe each rule in the words the block message shows, keyed by rule id.
RULE_DESCRIPTIONS = {
    "a_an_before_bracket": "`a`/`an` picked by spelling, not by how the token is said",
    "and_joins_two": "`, and` joining two things (keep the comma only to close a list of three or more)",
    "bang_in_double_quotes": "`!` inside double quotes in a command handed to the user (zsh history-expands it)",
    "banned_shorthand": "input-only shorthand (`cb`, `trix`, `wt`) in own prose",
    "circled_digit": "circled or enclosed digit glyph",
    "clipboard_claim_without_pbcopy": "clipboard copy claimed but no `pbcopy` ran this turn",
    "count_in_heading": "heading or bold lead-in names the list's size instead of the set",
    "date_without_weekday": "date in prose without its weekday (write `Wed, Sep 2`)",
    "do_not": "spelled-out `do not` (write `don't`)",
    "elided_path": "path with elided middle segments",
    "ellipsis_character": "ellipsis character (type three periods)",
    "em_dash": "em dash",
    "hotkey_glyph_beside_name": "hotkey names a key twice (write `Option(⌥) + D`)",
    "html_entity": "HTML entity (the terminal prints it raw)",
    "leak_word": "the word leak (name what actually happens)",
    "menu_c_not_commit": "`[c]` assigned to something other than commit",
    "menu_letter_collision": "two menu options collide on their first letter",
    "menu_paren_misaligned": "menu option parentheticals don't line up in one column",
    "objective_missing": "session objective file never written",
    "ungrouped_thousands": "number of four or more digits without comma grouping",
}

# Start every rule blocking; the replay demotes a rule here once its false alarms outweigh its catches.
RULE_MODES = dict.fromkeys(RULE_DESCRIPTIONS, BLOCK)

# Log ungrouped numbers only: in replies they're mostly ids (window, process, session) the rule exempts.
RULE_MODES["ungrouped_thousands"] = REPORT

# Log a comma before a lone `and` only: it's standard grammar the model keeps writing, so a block costs a turn and saves the reader nothing.
RULE_MODES["and_joins_two"] = REPORT

SNIPPET_CONTEXT_CHARS = 30

# Match a fence opener of three or more backticks or tildes; a fence closes only on the same character, at least as long.
FENCE_RE = re.compile(r"^[ \t]*(`{3,}|~{3,})")

# Pair a code span with a closing run as long as its opener, so a double-backtick span holding a backtick stays whole.
CODE_SPAN_RE = re.compile(r"(`+)(?!`).*?(?<!`)\1(?!`)")
BLOCKQUOTE_RE = re.compile(r"^\s*>")

EM_DASH_RE = re.compile("\u2014")
ELLIPSIS_RE = re.compile("\u2026")
CIRCLED_DIGIT_RE = re.compile("[\u2460-\u24ff\u2776-\u2793\u3251-\u325f\u32b1-\u32bf]")
HTML_ENTITY_RE = re.compile(r"&(?:lt|gt|amp|quot|apos|nbsp|#\d+|#x[0-9a-fA-F]+);")

# Match an imperative `do not`: opening a line, item or sentence (bold too) or after a joining word.
# Leave a mid-sentence statement (`I do not know`) alone.
DO_NOT_RE = re.compile(
    r"(?:^[ \t]*(?:[-*][ \t]+|\d+[.)][ \t]+)?|[.!?:;][ \t]+|\b(?:then|and|but|so|please)[ \t]+)(?:\*\*)?[Dd]o (?:not|NOT)\b",
    flags=re.MULTILINE | re.IGNORECASE,
)
LEAK_RE = re.compile(r"\bleak(?:s|ed|ing|age|y)?\b", flags=re.IGNORECASE)

# Require a real segment on each side, so a bare `/.../` quoting the rule itself passes.
ELIDED_PATH_RE = re.compile("[\\w.~-]/(?:\\.\\.\\.|\u2026)/[\\w.-]")

# Skip a token glued to a path, file name or bracket label (`tools/wt/`, `cb.json`, `[cb]`); a sentence's closing period still counts.
BANNED_SHORTHAND_RE = re.compile(r"(?<![\w\[/.@-])(?:cb|trix|wt)(?![\w\]/@-]|\.\w)")
HOTKEY_GLYPH_RE = re.compile(r"[⌘⌥⌃⇧]\s+(?:Cmd|Command|Opt|Option|Ctrl|Control|Shift)\b")

# Match spelled-out counts only: a bolded digit is usually a quantity (`**4 sets** chill one round`), not a list's size.
COUNT_WORDS = "two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"
COUNT_HEADING_RE = re.compile(
    r"^\s*(?:[-*]\s+|\d+\.\s+)?(?:"
    r"\*\*(?:the\s+)?(?:" + COUNT_WORDS + r")\s+[A-Za-z][\w-]*(?:\s+[\w-]+){0,4}:?\*\*"
    r"|#{1,6}\s+(?:the\s+)?(?:" + COUNT_WORDS + r")\s+[A-Za-z]"
    r")",
    flags=re.IGNORECASE | re.MULTILINE,
)

BRACKET_OPTION_SPAN_RE = re.compile(r"`\[[A-Za-z0-9]{1,4}\][^`]*`")

# Match an article before a bracket token, bolded and code-spanned or bare.
ARTICLE_BRACKET_RE = re.compile(r"\b([Aa]n?) (?:\*\*)?`?\[([A-Za-z0-9]{1,4})\]([A-Za-z-]*)")

# List the letters whose spoken name opens on a vowel sound (ay, ee, ef, aitch, eye, el, em, en, oh, ar, es, ex).
VOWEL_SOUND_LETTERS = "aefhilmnorsx"

MONTHS = (
    "January|February|March|April|June|July|August|September|October|November|December|"
    "Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sept|Sep|Oct|Nov|Dec"
)
MONTH_DAY_RE = re.compile(r"\b(?:" + MONTHS + r")\.? \d{1,2}\b(?!:\d)")
ISO_DATE_RE = re.compile(r"\b(?:19|20)\d\d-\d\d-\d\d\b")
WEEKDAY_BEFORE_RE = re.compile(
    r"(?:Mon|Tue|Tues|Wed|Thu|Thur|Thurs|Fri|Sat|Sun)[a-z]*\.?,? $",
)

# Trim these from a token's ends, so a date closing a sentence or a parenthetical still reads as prose.
TOKEN_EDGE_PUNCTUATION = "\"'()[]{}<>,.;:!?"

# Match a file extension ending a token, the sign a date sits in a file name that keeps ISO.
FILE_EXTENSION_RE = re.compile(r"\.[A-Za-z0-9]+$")

LIST_COMMA_RE = re.compile(r",(?!\d)")
SENTENCE_SPLIT_RE = re.compile(r"(?<=[.!?:;])\s+|\n")

THOUSANDS_RE = re.compile(r"(?<![\w#.:/$+\-\[])\d{4,}(?![\w.:/\-\]]|,\d)")
PORT_LEAD_RE = re.compile(r"(?:port|PR|issue|pid|PID|id)\s*$", flags=re.IGNORECASE)

MENU_OPTION_RE = re.compile(
    r"^(?P<lead>.*?)\*\*`\[(?P<prefix>[A-Za-z0-9]{1,4})\](?P<rest>[^`]*)`\*\*(?P<pad> *)(?P<tail>.*)$",
)
TREE_GLYPHS = "├└│─"

# Match an indented row naming its job in one plain word (`⚡ now`), with or without a parenthetical.
LABEL_ROW_RE = re.compile(r"^(?P<lead>\s+(?P<glyph>\S+) )(?P<word>[a-z]+)(?P<pad> *)(?P<tail>\(.*)?$")

# Name the cells an emoji takes; a bullet marker (`-`, `•`) takes fewer, so a list item never reads as a label row.
EMOJI_CELLS = 2

# Accept `[c]ommit` alone as a word; a longer label (`[c]ommit-only fold`) hands commit's letter to another action.
COMMIT_REMAINDER_RE = re.compile(r"ommit(?:\s|$)", flags=re.IGNORECASE)

# Name the emoji variation selector and the joiner, which take no cell of their own.
ZERO_WIDTH_JOINERS = "\ufe0f\u200d"
EMOJI_PRESENTATION_SELECTOR = "\ufe0f"

# Mark where the supplementary symbol planes start; every pictograph past it draws two cells wide.
FIRST_EMOJI_PLANE_CODE_POINT = 0x1F000

CLIPBOARD_CLAIM_RE = re.compile(r"copied to (?:your |the )?clipboard", flags=re.IGNORECASE)

# Count a backtick as a quote mark too: a code span holding only the banned text names it.
QUOTE_MARKS = "\"'`\u201c\u201d\u2018\u2019"


def strip_fences(text: str) -> str:
    """
    Returns the text with every fenced code block removed, indented fences included.

    :param text: Markdown reply text.
    :return: The text with fence lines and their contents dropped.
    """
    return "\n".join(line for kind, line in classify_lines(text=text) if kind == "prose")


def classify_lines(text: str) -> list[tuple[str, str]]:
    """
    Returns each line tagged as a fence line, a line inside a fence or prose.

    A fence closes only on a run of its own character at least as long as the
    opener, so a four-backtick fence can wrap a three-backtick example.

    :param text: Markdown reply text.
    :return: (kind, line) pairs in order, kind one of "fence", "code" or "prose".
    """
    tagged: list[tuple[str, str]] = []
    opener = ""
    for line in text.splitlines():
        match = FENCE_RE.match(line)
        if not opener and match:
            opener = match.group(1)
            tagged.append(("fence", line))
        elif opener and is_fence_close(line=line, opener=opener):
            opener = ""
            tagged.append(("fence", line))
        elif opener:
            tagged.append(("code", line))
        else:
            tagged.append(("prose", line))
    return tagged


def is_fence_close(
    line: str,
    opener: str,
) -> bool:
    """
    Returns whether a line closes the fence its opener started.

    :param line: Line inside an open fence.
    :param opener: The opening run of backticks or tildes (e.g. "````").
    :return: True for a bare run of the opener's character at least as long.
    """
    stripped = line.strip()
    return len(stripped) >= len(opener) and stripped == opener[0] * len(stripped)


def to_prose(text: str) -> str:
    """
    Returns the reply's prose: fences, blockquotes and inline code spans removed.

    Code and quoted material carry other people's text, so the prose rules skip them.

    :param text: Markdown reply text.
    :return: The prose with exempt regions blanked out.
    """
    return CODE_SPAN_RE.sub(" ", drop_blockquotes(text=strip_fences(text=text)))


def drop_blockquotes(text: str) -> str:
    """
    Returns the text without its blockquote lines, which quote someone else.

    :param text: Markdown text.
    :return: The text minus every line opening with `>`.
    """
    return "\n".join(line for line in text.splitlines() if not BLOCKQUOTE_RE.match(line))


def blank_non_option_spans(text: str) -> str:
    """
    Returns the text with every code span blanked except a bare bracket option (`[x]remainder`).

    An article inside a quoted example (`a [x] row`) is code, not prose, but the
    article before a real option has to see that option's letters.

    :param text: Markdown text without fences or blockquotes.
    :return: The text with non-option spans replaced by a space.
    """
    return CODE_SPAN_RE.sub(
        lambda span: span.group(0) if BRACKET_OPTION_SPAN_RE.fullmatch(span.group(0)) else " ",
        text,
    )


def snippet_around(
    text: str,
    start: int,
    end: int,
) -> str:
    """
    Returns the match with a little context on each side, flattened to one line.

    :param text: Text the match came from.
    :param start: Index where the match starts.
    :param end: Index where the match ends.
    :return: The context window, whitespace collapsed.
    """
    window = text[max(0, start - SNIPPET_CONTEXT_CHARS) : end + SNIPPET_CONTEXT_CHARS]
    return " ".join(window.split())


def find_pattern(
    rule: str,
    pattern: re.Pattern[str],
    text: str,
) -> list[Hit]:
    """
    Returns one hit per match of a pattern.

    :param rule: Rule id the hits carry.
    :param pattern: Pattern whose matches break the rule.
    :param text: Text to scan.
    :return: Hits in match order, quoted mentions skipped.
    """
    return [
        Hit(rule=rule, snippet=snippet_around(text=text, start=match.start(), end=match.end()))
        for match in pattern.finditer(text)
        if not is_quoted_mention(text=text, start=match.start(), end=match.end())
    ]


def is_quoted_mention(
    text: str,
    start: int,
    end: int,
) -> bool:
    """
    Returns whether a match sits alone inside quotes, naming the word rather than using it.

    A reply that cites a rule ("leak", "Copied to your clipboard") quotes the
    banned text without breaking the rule.

    :param text: Text the match came from.
    :param start: Index where the match starts.
    :param end: Index where the match ends.
    :return: True when a quote mark sits right before and right after the match.
    """
    before = text[start - 1] if start > 0 else ""
    after = text[end] if end < len(text) else ""
    return before in QUOTE_MARKS and after in QUOTE_MARKS


def expected_article(
    prefix: str,
    remainder: str,
) -> str | None:
    """
    Returns the article a bracket token takes when read aloud, or None when it can't tell.

    A bare token is said as letter names (`an [x]`, said "ex"); a token with a
    remainder is said as the word (`a [f]old`).

    :param prefix: Letters inside the brackets (e.g. "x", "cb").
    :param remainder: Letters after the closing bracket (e.g. "old"), or "".
    :return: "a", "an" or None for a word whose sound the spelling can't settle.
    """
    first = prefix[0].lower()
    if remainder:
        if first == "o" and remainder.lower().startswith(("ne", "nce")):
            return "a"
        elif first in "aeio":
            return "an"
        elif first in "hu":
            return None
        else:
            return "a"
    elif first.isdigit():
        if first == "8" or prefix in ("11", "18"):
            return "an"
        else:
            return "a"
    elif first in VOWEL_SOUND_LETTERS:
        return "an"
    else:
        return "a"


def find_article_mismatches(text: str) -> list[Hit]:
    """
    Returns hits for an `a`/`an` that doesn't match how the next bracket token is said.

    :param text: Reply text with fences already removed.
    :return: Hits in match order.
    """
    hits: list[Hit] = []
    for match in ARTICLE_BRACKET_RE.finditer(text):
        article = match.group(1).lower()

        # Skip an article inside a code span: it quotes an example rather than reading as prose.
        if match.start() > 0 and text[match.start() - 1] == "`":
            continue
        expected = expected_article(prefix=match.group(2), remainder=match.group(3))
        if expected is None:
            continue

        if article != expected:
            hits.append(
                Hit(
                    rule="a_an_before_bracket",
                    snippet=snippet_around(text=text, start=match.start(), end=match.end()),
                )
            )
    return hits


def find_count_headings(text: str) -> list[Hit]:
    """
    Returns hits for a heading or bold lead-in that counts its list.

    :param text: Reply text with fences already removed.
    :return: Hits in match order, one per offending line.
    """
    hits: list[Hit] = []
    for line in text.splitlines():
        if COUNT_HEADING_RE.search(line):
            hits.append(Hit(rule="count_in_heading", snippet=" ".join(line.split())))
    return hits


def find_dates_without_weekday(prose: str) -> list[Hit]:
    """
    Returns hits for a month-day or ISO date in prose with no weekday right before it.

    A date inside a bare path or file name passes, since file names keep ISO.

    :param prose: Reply prose, code and quotes removed.
    :return: Hits in match order.
    """
    hits: list[Hit] = []
    for pattern in (MONTH_DAY_RE, ISO_DATE_RE):
        for match in pattern.finditer(prose):
            before = prose[max(0, match.start() - 12) : match.start()]
            if WEEKDAY_BEFORE_RE.search(before):
                continue

            if is_in_file_name(prose=prose, start=match.start(), end=match.end()):
                continue

            hits.append(
                Hit(
                    rule="date_without_weekday",
                    snippet=snippet_around(text=prose, start=match.start(), end=match.end()),
                )
            )
    return hits


def is_in_file_name(
    prose: str,
    start: int,
    end: int,
) -> bool:
    """
    Returns whether a date sits inside a bare path or file name, where ISO is the right form.

    :param prose: Reply prose, code and quotes removed.
    :param start: Offset where the date starts.
    :param end: Offset just past the date.
    :return: True when the date's whitespace-delimited token holds a `/` or ends in a file extension.
    """
    token_start = start
    while token_start > 0 and not prose[token_start - 1].isspace():
        token_start -= 1

    token_end = end
    while token_end < len(prose) and not prose[token_end].isspace():
        token_end += 1

    token = prose[token_start:token_end].strip(TOKEN_EDGE_PUNCTUATION)
    if "/" in token:
        return True
    else:
        return FILE_EXTENSION_RE.search(token) is not None


def find_and_joining_two(prose: str) -> list[Hit]:
    """
    Returns hits for a `, and` that joins two things rather than closing a list of three or more.

    A list's `, and` follows an earlier comma in the same sentence; a lone one
    joins two clauses or two items.

    :param prose: Reply prose, code and quotes removed.
    :return: Hits in sentence order.
    """
    hits: list[Hit] = []
    for sentence in SENTENCE_SPLIT_RE.split(prose):
        for match in re.finditer(r", and\b", sentence):
            if LIST_COMMA_RE.search(sentence[: match.start()]):
                continue

            hits.append(
                Hit(
                    rule="and_joins_two",
                    snippet=snippet_around(text=sentence, start=match.start(), end=match.end()),
                )
            )
    return hits


def find_ungrouped_thousands(prose: str) -> list[Hit]:
    """
    Returns hits for a number of four or more digits a person reads without comma grouping.

    Skips the identifier-shaped ones: years, version and path pieces, ports, ids.

    :param prose: Reply prose, code and quotes removed.
    :return: Hits in match order.
    """
    hits: list[Hit] = []
    for match in THOUSANDS_RE.finditer(prose):
        digits = match.group(0)
        is_year = len(digits) == 4 and digits.startswith(("19", "20"))
        follows_id_word = PORT_LEAD_RE.search(prose[max(0, match.start() - 8) : match.start()]) is not None
        if is_year or follows_id_word:
            continue

        hits.append(
            Hit(
                rule="ungrouped_thousands",
                snippet=snippet_around(text=prose, start=match.start(), end=match.end()),
            )
        )
    return hits


def handed_command_lines(text: str) -> list[str]:
    """
    Returns the commands a reply hands the user to paste.

    Counts a `! <command>` line (bare, in a code span or in a fence) and every
    line of a fence whose lead-in carries the 📎 clipboard notice.

    :param text: Full reply text, fences included.
    :return: Command lines in reply order.
    """
    commands: list[str] = []
    fence_is_handed = False
    recent_prose: list[str] = []
    for kind, line in classify_lines(text=text):
        if kind == "fence":
            fence_is_handed = any("📎" in prose_line for prose_line in recent_prose[-2:])
            continue

        if kind == "code":
            if fence_is_handed or line.lstrip().startswith("! "):
                commands.append(line.strip())
            continue

        if line.strip():
            recent_prose.append(line)
        for span in CODE_SPAN_RE.finditer(line):
            content = span.group(0).strip("`").strip()
            if content.startswith("! "):
                commands.append(content)
        if line.lstrip().startswith("! "):
            commands.append(line.strip())
    return commands


def has_bang_in_double_quotes(command: str) -> bool:
    """
    Returns whether a command carries a `!` zsh would history-expand inside double quotes.

    Single quotes protect a `!`; so does a following space, `=` or `(`, which zsh
    never expands.

    :param command: One command line as the user would paste it.
    :return: True when a double-quoted string holds an expandable `!`.
    """
    in_single = False
    in_double = False
    for index, character in enumerate(command):
        following = command[index + 1] if index + 1 < len(command) else " "
        if character == "'" and not in_double:
            in_single = not in_single
        elif character == '"' and not in_single:
            in_double = not in_double
        elif character == "!" and in_double and following not in " \t=(":
            return True
    return False


def find_bang_in_double_quotes(text: str) -> list[Hit]:
    """
    Returns hits for handed commands whose double quotes carry a `!`.

    :param text: Full reply text, fences included.
    :return: Hits in reply order.
    """
    return [
        Hit(rule="bang_in_double_quotes", snippet=command)
        for command in handed_command_lines(text=text)
        if has_bang_in_double_quotes(command=command)
    ]


def display_width(text: str) -> int:
    """
    Returns the number of terminal cells a string takes.

    :param text: Rendered text.
    :return: Cell count, wide characters and emoji counted twice, combining marks not at all.
    """
    width = 0
    for index, character in enumerate(text):
        following = text[index + 1] if index + 1 < len(text) else ""
        if unicodedata.combining(character) or character in ZERO_WIDTH_JOINERS:
            continue
        elif unicodedata.east_asian_width(character) in ("W", "F"):
            width += 2
        elif ord(character) >= FIRST_EMOJI_PLANE_CODE_POINT:
            # Count a pictograph the width table calls narrow (the up and down triangles) as the terminal draws it.
            width += 2
        elif following == EMOJI_PRESENTATION_SELECTOR:
            # Count a text-default symbol the selector turns into an emoji (the hammer and wrench) as wide, as the terminal draws it.
            width += 2
        else:
            width += 1
    return width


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


def group_menus(text: str) -> list[list[re.Match[str]]]:
    """
    Returns the reply's bracket menus, each a run of consecutive option lines.

    :param text: Reply text with fences already removed.
    :return: Menus in reply order, each holding its option matches.
    """
    menus: list[list[re.Match[str]]] = []
    current: list[re.Match[str]] = []
    for line in text.splitlines():
        match = MENU_OPTION_RE.match(line)
        if match:
            current.append(match)
            continue

        # Keep a menu open across an unbracketed label row or a bare tree line; only a blank or prose line ends it.
        if current and line.strip() and any(glyph in line for glyph in TREE_GLYPHS):
            continue

        if current:
            menus.append(current)
        current = []
    if current:
        menus.append(current)
    return menus


def prefixes_collide(
    first: str,
    second: str,
) -> bool:
    """
    Returns whether two bracket prefixes collide on their first letter.

    A bare letter collides with any other prefix starting with it, except the
    row's own sub-options: a digit suffix (`[c1]` under `[c]ommit`), the doubled
    letter (`[xx]` under `[x]`) and the you-pick `u` (`[cu]`).

    :param first: One option's bracket letters.
    :param second: Another option's bracket letters.
    :return: True when a one-letter reply could mean either option.
    """
    one = first.lower()
    other = second.lower()
    if one == other:
        return True
    elif len(one) == 1 and other.startswith(one):
        return not is_sub_option_suffix(letter=one, suffix=other[1:])
    elif len(other) == 1 and one.startswith(other):
        return not is_sub_option_suffix(letter=other, suffix=one[1:])
    else:
        return False


def is_sub_option_suffix(
    letter: str,
    suffix: str,
) -> bool:
    """
    Returns whether the letters after a row's own letter mark one of its sub-options.

    :param letter: The parent row's bare letter (e.g. "x").
    :param suffix: What follows that letter in the other prefix (e.g. "2", "x", "u").
    :return: True for a draft number or its `N` placeholder, the doubled letter or the you-pick `u`.
    """
    return suffix.isdigit() or suffix in (letter, "u", "n")


def is_tree_row(option: re.Match[str]) -> bool:
    """
    Returns whether a menu option hangs off a parent row as a tree row.

    :param option: A `MENU_OPTION_RE` match.
    :return: True when the option's lead holds a tree glyph.
    """
    return any(glyph in option.group("lead") for glyph in TREE_GLYPHS)


def is_parent_letter_row(
    menu: Sequence[re.Match[str]],
    parent_index: int,
    row_index: int,
) -> bool:
    """
    Returns whether a tree row repeats its own parent row's letter.

    Such a row is the parent's action with one setting picked (fold's `[f]`
    row keeps the target's subject), so a reply of that letter means the
    same action either way.

    :param menu: Option matches of one menu, in reply order.
    :param parent_index: Index of the candidate parent row.
    :param row_index: Index of the later row to test.
    :return: True when the later row is a tree row under that parent with the same letters.
    """
    for later in menu[parent_index + 1 : row_index + 1]:
        if not is_tree_row(option=later):
            return False
    return menu[row_index].group("prefix").lower() == menu[parent_index].group("prefix").lower()


def find_menu_problems(text: str) -> list[Hit]:
    """
    Returns hits for bracket menus with colliding letters, a misused `[c]` or ragged parentheticals.

    :param text: Reply text with fences already removed.
    :return: Hits in menu order.
    """
    hits: list[Hit] = []
    for menu in group_menus(text=text):
        for index, option in enumerate(menu):
            prefix = option.group("prefix")
            rest = option.group("rest")
            if prefix.lower() == "c" and not COMMIT_REMAINDER_RE.match(rest):
                hits.append(Hit(rule="menu_c_not_commit", snippet=f"[{prefix}]{rest}"))

            for other_index in range(index + 1, len(menu)):
                other = menu[other_index]
                if is_parent_letter_row(
                    menu=menu,
                    parent_index=index,
                    row_index=other_index,
                ):
                    continue

                if prefixes_collide(first=prefix, second=other.group("prefix")):
                    hits.append(
                        Hit(
                            rule="menu_letter_collision",
                            snippet=f"[{prefix}]{rest} vs [{other.group('prefix')}]{other.group('rest')}",
                        )
                    )

        # Compare columns within the top-level rows and within tree rows separately; each set aligns among itself.
        for is_tree in (False, True):
            columns: dict[int, str] = {}
            for option in menu:
                if (
                    not option.group("tail").startswith("(")
                    or any(glyph in option.group("lead") for glyph in TREE_GLYPHS) != is_tree
                ):
                    continue

                label = f"[{option.group('prefix')}]{option.group('rest')}"
                rendered = f"{option.group('lead')}{label}{option.group('pad')}".replace("**", "").replace("`", "")
                columns.setdefault(display_width(text=rendered), label)
            if len(columns) > 1:
                hits.append(Hit(rule="menu_paren_misaligned", snippet=", ".join(columns.values())))
    return hits


def claims_clipboard_copy(text: str) -> bool:
    """
    Returns whether a reply tells the user something is on their clipboard.

    :param text: Full reply text.
    :return: True when the prose carries a copied-to-clipboard notice.
    """
    prose = to_prose(text=text)
    for match in CLIPBOARD_CLAIM_RE.finditer(prose):
        if not is_quoted_mention(text=prose, start=match.start(), end=match.end()):
            return True
    return False


def is_human_prompt(entry: Mapping[str, Any]) -> bool:
    """
    Returns whether a transcript entry is a prompt the user typed, as opposed to a tool result.

    :param entry: One parsed transcript line.
    :return: True for a user turn that carries text and no tool result.
    """
    content = (entry.get("message") or {}).get("content")
    if entry.get("type") != "user" or entry.get("isMeta"):
        return False
    elif isinstance(content, str):
        return True
    elif isinstance(content, list):
        kinds = {part.get("type") for part in content if isinstance(part, dict)}
        return "tool_result" not in kinds
    else:
        return False


def turn_ran_pbcopy(entries: Sequence[Mapping[str, Any]]) -> bool:
    """
    Returns whether a Bash call after the latest user prompt ran `pbcopy`.

    :param entries: Parsed transcript lines, oldest first.
    :return: True when the current turn piped something to the clipboard.
    """
    start = 0
    for index, entry in enumerate(entries):
        if is_human_prompt(entry=entry):
            start = index

    for entry in entries[start:]:
        if entry.get("type") != "assistant":
            continue

        for part in (entry.get("message") or {}).get("content") or []:
            if is_pbcopy_call(part=part):
                return True
    return False


def is_print_mode(entries: Sequence[Mapping[str, Any]]) -> bool:
    """
    Returns whether a transcript belongs to a scripted `claude --print` run rather than a chat.

    A print run's reply feeds a script (often as JSON), so sending it back for a
    style fix would break the caller. Its first event is a queue operation where
    a chat's is the user's prompt, the same test `ai/claude/prune.sh` uses. A
    transcript with neither yet reads as a chat, so the rules fail toward checking.

    :param entries: Parsed transcript lines, oldest first.
    :return: True when a queue operation comes before any user prompt.
    """
    for entry in entries:
        if entry.get("type") == "queue-operation":
            return True
        elif entry.get("type") == "user":
            return False
    return False


def is_pbcopy_call(part: object) -> bool:
    """
    Returns whether one assistant content part is a Bash call that runs `pbcopy`.

    :param part: One item of an assistant message's content list.
    :return: True for a Bash tool use whose command mentions `pbcopy`.
    """
    if not isinstance(part, dict) or part.get("type") != "tool_use" or part.get("name") != "Bash":
        return False
    else:
        return "pbcopy" in str((part.get("input") or {}).get("command", ""))


def find_text_hits(text: str) -> list[Hit]:
    """
    Returns every hit the reply's own text produces, with no outside state.

    :param text: Full reply text.
    :return: Hits grouped by rule, in rule order.
    """
    unfenced = strip_fences(text=text)
    prose = to_prose(text=text)
    unquoted = drop_blockquotes(text=text)
    unquoted_prose = drop_blockquotes(text=unfenced)
    options_only = blank_non_option_spans(text=unquoted_prose)
    hits: list[Hit] = []
    hits += find_pattern(rule="em_dash", pattern=EM_DASH_RE, text=unquoted)
    hits += find_pattern(rule="ellipsis_character", pattern=ELLIPSIS_RE, text=unquoted)
    hits += find_pattern(rule="circled_digit", pattern=CIRCLED_DIGIT_RE, text=unquoted)
    hits += find_pattern(rule="html_entity", pattern=HTML_ENTITY_RE, text=prose)
    hits += find_pattern(rule="do_not", pattern=DO_NOT_RE, text=prose)
    hits += find_pattern(rule="leak_word", pattern=LEAK_RE, text=prose)
    hits += find_pattern(rule="elided_path", pattern=ELIDED_PATH_RE, text=unquoted_prose)
    hits += find_pattern(rule="banned_shorthand", pattern=BANNED_SHORTHAND_RE, text=prose)
    hits += find_pattern(rule="hotkey_glyph_beside_name", pattern=HOTKEY_GLYPH_RE, text=prose)
    hits += find_count_headings(text=unfenced)
    hits += find_article_mismatches(text=options_only)
    hits += find_dates_without_weekday(prose=prose)
    hits += find_and_joining_two(prose=prose)
    hits += find_ungrouped_thousands(prose=prose)
    hits += find_bang_in_double_quotes(text=text)
    hits += find_menu_problems(text=unfenced)
    return hits


def find_hits(
    text: str,
    ran_pbcopy: bool,
    objective_missing: bool,
) -> list[Hit]:
    """
    Returns every hit for a reply, folding in the turn state the hook gathered.

    :param text: Full reply text.
    :param ran_pbcopy: Whether a Bash call this turn ran `pbcopy`.
    :param objective_missing: Whether the session objective file is missing and not yet reminded.
    :return: Hits in rule order.
    """
    hits = find_text_hits(text=text)
    if claims_clipboard_copy(text=text) and not ran_pbcopy:
        hits.append(Hit(rule="clipboard_claim_without_pbcopy", snippet="Copied to your clipboard"))
    if objective_missing:
        hits.append(Hit(rule="objective_missing", snippet="/tmp/claude/<session>/objective"))
    return hits


def split_by_mode(
    hits: Iterable[Hit],
    modes: Mapping[str, str],
) -> tuple[list[Hit], list[Hit]]:
    """
    Returns the hits split into the ones that block and the ones only logged.

    :param hits: Hits from `find_hits`.
    :param modes: Mode per rule id (e.g. `RULE_MODES`).
    :return: Blocking hits, then report-only hits.
    """
    blocking = [hit for hit in hits if modes[hit.rule] == BLOCK]
    reported = [hit for hit in hits if modes[hit.rule] == REPORT]
    return blocking, reported


def build_reason(
    hits: Sequence[Hit],
    padded_rows: Sequence[str],
) -> str:
    """
    Builds the block message listing each broken rule and the text that broke it.

    :param hits: Blocking hits, in rule order.
    :param padded_rows: Menu rows `align_menu_parens.py` repadded, shown so the fix is a copy (e.g. a `[b]ank` row with its spaces fixed).
    :return: The reason Claude sees, with a reply instruction at the end.
    """
    reason = "Your last message breaks Output rules in ~/.claude/CLAUDE.md:\n"
    reason += "\n"
    for hit in hits:
        reason += f"- {RULE_DESCRIPTIONS[hit.rule]}: {hit.snippet}\n"
    if padded_rows:
        reason += "\nMenu rows padded by align_menu_parens.py, ready to copy:\n"
        reason += "\n"
        for row in padded_rows:
            reason += f"{row}\n"
    reason += "\n┌─ 🤖 for Claude ───────────────────────────────────────────────────────"
    reason += "\n│ Reply with only the corrected lines, per CLAUDE.md Output."
    reason += "\n└───────────────────────────────────────────────────────────────────────"
    return reason
