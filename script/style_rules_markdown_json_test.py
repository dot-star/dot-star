#!/usr/bin/env python3
"""Tests for style_rules_markdown_json: which JSON samples need reformatting."""

import unittest

from style_rules_markdown_json import RULE
from style_rules_markdown_json import find_markdown_json_violations


class FindMarkdownJsonViolationsTest(unittest.TestCase):
    """Test the `find_markdown_json_violations` function."""

    def test_passes_sorted_two_space_sample(self) -> None:
        """Ensure find_markdown_json_violations returns nothing when the sample is canonical."""
        lines = [
            "```json",
            "{",
            '  "bar": "baz",',
            '  "foo": false',
            "}",
            "```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])

    def test_flags_unsorted_keys(self) -> None:
        """Ensure find_markdown_json_violations spans the fence when keys are out of order."""
        lines = [
            "intro",
            "```json",
            "{",
            '  "foo": false,',
            '  "bar": "baz"',
            "}",
            "```",
        ]

        findings = find_markdown_json_violations(lines=lines)

        self.assertEqual(
            [(finding.rule, finding.first_line, finding.last_line) for finding in findings], [(RULE, 2, 7)]
        )

    def test_flags_one_line_object(self) -> None:
        """Ensure find_markdown_json_violations flags a sample packed onto one line."""
        lines = [
            "```json",
            '{"bar": "baz"}',
            "```",
        ]

        self.assertEqual(len(find_markdown_json_violations(lines=lines)), 1)

    def test_skips_sample_that_does_not_parse(self) -> None:
        """Ensure find_markdown_json_violations leaves a shape sample with an ellipsis alone."""
        lines = [
            "```json",
            '{"foo": ...}',
            "```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])

    def test_accepts_sample_nested_in_a_list(self) -> None:
        """Ensure find_markdown_json_violations strips the fence's own indent before comparing."""
        lines = [
            "- Example:",
            "",
            "  ```json",
            "  {",
            '    "foo": 1',
            "  }",
            "  ```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])

    def test_keeps_number_literals_and_escapes_as_written(self) -> None:
        """Ensure find_markdown_json_violations passes `1e5`, `1.50` and a `\\u` escape a round trip would rewrite."""
        lines = [
            "```json",
            "{",
            '  "name": "caf\\u00e9",',
            '  "price": 1.50,',
            '  "size": 1e5',
            "}",
            "```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])

    def test_skips_sample_with_duplicate_keys(self) -> None:
        """Ensure find_markdown_json_violations leaves a sample repeating a key alone."""
        lines = [
            "```json",
            "{",
            '  "foo": 1,',
            '  "foo": 2',
            "}",
            "```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])

    def test_ignores_other_fences(self) -> None:
        """Ensure find_markdown_json_violations ignores a fence tagged with another language."""
        lines = [
            "```python",
            '{"foo": 1, "bar": 2}',
            "```",
        ]

        self.assertEqual(find_markdown_json_violations(lines=lines), [])


if __name__ == "__main__":
    unittest.main()
