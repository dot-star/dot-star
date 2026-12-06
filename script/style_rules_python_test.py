#!/usr/bin/env python3
"""Tests for style_rules_python: which signatures break the parameter rules."""

import unittest

from style_rules_python import DEFAULT_RULE
from style_rules_python import ONE_PER_LINE_RULE
from style_rules_python import find_python_violations


def rules_by_line(
    source: str,
) -> list[tuple[str, int]]:
    """
    Returns (rule, line) pairs for each finding in `source`.

    :param source: Python source text (e.g. "def f(a=1): pass").
    :return: Pairs in line order.
    """
    return [(finding.rule, finding.first_line) for finding in find_python_violations(lines=source.splitlines())]


class FindPythonViolationsTest(unittest.TestCase):
    """Test the `find_python_violations` function."""

    def test_flags_positional_default(self) -> None:
        """Ensure find_python_violations flags a parameter given a default."""
        self.assertEqual(rules_by_line("def render(theme='dark') -> None:\n    pass\n"), [(DEFAULT_RULE, 1)])

    def test_flags_keyword_only_default(self) -> None:
        """Ensure find_python_violations flags a keyword-only parameter given a default."""
        source = "def render(\n    *,\n    theme: str = 'dark',\n) -> None:\n    pass\n"

        self.assertEqual(rules_by_line(source), [(DEFAULT_RULE, 1)])

    def test_flags_two_parameters_on_the_def_line(self) -> None:
        """Ensure find_python_violations flags two parameters sharing the def line."""
        self.assertEqual(rules_by_line("def f(a: int, b: int) -> None:\n    pass\n"), [(ONE_PER_LINE_RULE, 1)])

    def test_counts_self_as_a_parameter(self) -> None:
        """Ensure find_python_violations counts `self` toward the two-parameter threshold."""
        source = "class Foo:\n    def run(self, job: str) -> None:\n        pass\n"

        self.assertEqual(rules_by_line(source), [(ONE_PER_LINE_RULE, 2)])

    def test_flags_two_parameters_sharing_a_later_line(self) -> None:
        """Ensure find_python_violations flags a split signature that still packs two on a line."""
        source = "def f(\n    a: int, b: int,\n) -> None:\n    pass\n"

        self.assertEqual(rules_by_line(source), [(ONE_PER_LINE_RULE, 1)])

    def test_passes_one_parameter_per_line(self) -> None:
        """Ensure find_python_violations passes a signature with each parameter on its own line."""
        source = "def f(\n    a: int,\n    b: int,\n) -> None:\n    pass\n"

        self.assertEqual(rules_by_line(source), [])

    def test_passes_single_parameter_on_one_line(self) -> None:
        """Ensure find_python_violations passes a one-parameter signature kept on the def line."""
        self.assertEqual(rules_by_line("def close(self) -> None:\n    pass\n"), [])

    def test_returns_nothing_when_source_does_not_parse(self) -> None:
        """Ensure find_python_violations stays quiet on a syntax error."""
        self.assertEqual(rules_by_line("def f(:\n"), [])


if __name__ == "__main__":
    unittest.main()
