"""
Check that every JSON sample in markdown is pretty-printed with sorted keys.

Import-only (no shebang, not executable): `check_changed_lines_style.py` runs it.
Per `ai/contexts/code-style.md`, a JSON sample uses a two-space indent, one key
per line and keys in code-point order, so adding a key diffs as one line.
"""

import json

from style_rules_findings import Finding

RULE = "markdown-json-sample"

# Stand in for a number literal during the round trip, so `1e5` or `1.50` comes back as written.
LITERAL_MARKER = "@@json-literal-{}@@"


class DuplicateKeyError(ValueError):
    """Indicates a JSON object repeats a key, which a round trip would silently collapse."""


def _reject_duplicate_keys(
    pairs: list[tuple[str, object]],
) -> dict[str, object]:
    """
    Builds an object from its key/value pairs, refusing a repeated key.

    :param pairs: The object's pairs in source order.
    :return: The object.
    :raises DuplicateKeyError: When a key repeats.
    """
    document: dict[str, object] = {}
    for key, value in pairs:
        if key in document:
            raise DuplicateKeyError(key)
        document[key] = value
    return document


def _canonical_forms(
    text: str,
) -> set[str] | None:
    """
    Returns the sorted, two-space renderings of a JSON document that keep its literals as written.

    Number literals pass through untouched, and both string-escape styles count
    (`"é"` and `"\\u00e9"`), so only key order and layout can make a sample fail.

    :param text: A fence body.
    :return: The accepted renderings, or None when the body isn't a JSON document
        or repeats a key.
    """
    literals: list[str] = []

    def keep_literal(
        literal: str,
    ) -> str:
        """
        Returns a marker standing in for one number literal.

        :param literal: The literal as written (e.g. "1e5").
        :return: The marker string recorded for it.
        """
        literals.append(literal)
        return LITERAL_MARKER.format(len(literals) - 1)

    try:
        document = json.loads(
            text,
            object_pairs_hook=_reject_duplicate_keys,
            parse_constant=keep_literal,
            parse_float=keep_literal,
            parse_int=keep_literal,
        )
    except (json.JSONDecodeError, DuplicateKeyError):
        return None
    forms: set[str] = set()
    for ensure_ascii in (False, True):
        rendered = json.dumps(
            document,
            ensure_ascii=ensure_ascii,
            indent=2,
            sort_keys=True,
        )
        for index, literal in enumerate(literals):
            rendered = rendered.replace(f'"{LITERAL_MARKER.format(index)}"', literal)
        forms.add(rendered)
    return forms


def find_markdown_json_violations(
    lines: list[str],
) -> list[Finding]:
    """
    Returns a finding for each ```json fence whose body isn't canonically formatted.

    A fence that doesn't parse (a sample with `...` or comments in it) is left
    alone, since it shows a shape rather than a document.

    :param lines: The markdown file's lines, without trailing newlines.
    :return: One finding per offending fence, spanning the whole fence.
    """
    findings: list[Finding] = []
    fence_start: int | None = None
    fence_indent = ""
    body: list[str] = []
    for index, line in enumerate(lines):
        line_number = index + 1
        stripped = line.strip()
        if fence_start is None:
            if stripped == "```json":
                fence_start = line_number
                fence_indent = line[: len(line) - len(line.lstrip())]
                body = []
        elif stripped == "```":
            finding = _check_fence(
                body=body,
                first_line=fence_start,
                last_line=line_number,
            )
            if finding is not None:
                findings.append(finding)
            fence_start = None
        else:
            body.append(_strip_prefix(line=line, prefix=fence_indent))
    return findings


def _strip_prefix(
    line: str,
    prefix: str,
) -> str:
    """
    Returns `line` without the fence's own indent, so a sample nested in a list compares cleanly.

    :param line: One body line of the fence.
    :param prefix: Whitespace the opening fence was indented by (e.g. "  ").
    :return: The line with that indent removed when present.
    """
    if line.startswith(prefix):
        return line[len(prefix) :]
    else:
        return line


def _check_fence(
    body: list[str],
    first_line: int,
    last_line: int,
) -> Finding | None:
    """
    Returns a finding when the fence body parses as JSON but isn't in canonical form.

    :param body: Lines between the fences, indent removed.
    :param first_line: Line number of the opening fence.
    :param last_line: Line number of the closing fence.
    :return: The finding, or None when the body is canonical or isn't JSON.
    """
    text = "\n".join(body)
    canonical_forms = _canonical_forms(text=text)
    if canonical_forms is None or text.strip() in canonical_forms:
        return None
    else:
        return Finding(
            rule=RULE,
            first_line=first_line,
            last_line=last_line,
            message="JSON sample isn't 2-space indented with sorted keys (`jq --sort-keys` form)",
        )
