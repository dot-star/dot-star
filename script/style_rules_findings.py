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

    def touches(
        self,
        line_numbers: set[int],
    ) -> bool:
        """
        Returns whether any line of the finding's span is in `line_numbers`.

        :param line_numbers: 1-based line numbers an edit added (e.g. {3, 4}).
        :return: True when the span and the set overlap.
        """
        for line_number in range(self.first_line, self.last_line + 1):
            if line_number in line_numbers:
                return True
        return False
