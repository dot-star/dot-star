"""
Hold the finding shape every `style_rules_*` checker returns.

Import-only (no shebang, not executable): `check_changed_lines_style.py` and the
checkers share it.
"""

from dataclasses import dataclass


@dataclass(frozen=True)
class Finding:
    """Represents one style violation spanning a range of lines in a file."""

    rule: str
    first_line: int
    last_line: int
    message: str
