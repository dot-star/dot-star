"""
Hold the finding shape every `style_rules_*` checker returns.

Import-only (no shebang, not executable): `check_style_rules.py` and the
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
