#!/usr/bin/env python3
"""Tests for style_rules_comments: which comments need a gap above or a trim."""

import unittest

from style_rules_comments import CAP_RULE
from style_rules_comments import GAP_RULE
from style_rules_comments import find_comment_violations


def rules_by_line(
    source: str,
    language: str,
) -> list[tuple[str, int]]:
    """
    Returns (rule, line) pairs for each finding in `source`.

    :param source: Source text.
    :param language: Which opener set applies (e.g. "shell", "python").
    :return: Pairs in line order.
    """
    findings = find_comment_violations(lines=source.splitlines(), language=language)
    return [(finding.rule, finding.first_line) for finding in findings]


class GapRuleTest(unittest.TestCase):
    """Test the blank-line-above rule."""

    def test_flags_comment_flush_under_code(self) -> None:
        """Ensure find_comment_violations flags a comment sitting right under a code line."""
        source = "x=1\ny=2\n# Set z.\nz=3\n"

        self.assertEqual(rules_by_line(source, language="shell"), [(GAP_RULE, 2)])

    def test_flags_comment_under_substitution_or_array(self) -> None:
        """Ensure find_comment_violations flags a comment flush under a line ending in `)`."""
        source = "x=$(foo)\n# Set y.\ny=1\narr=(a b)\n# Set z.\nz=1\n"

        self.assertEqual(rules_by_line(source, language="shell"), [(GAP_RULE, 1), (GAP_RULE, 4)])

    def test_passes_comment_under_case_arm(self) -> None:
        """Ensure find_comment_violations passes a comment opening a `case` arm."""
        source = 'case "${x}" in\n"a"|b)\n    # Handle a.\n    y=1\n    ;;\nesac\n'

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_passes_comment_after_blank_line(self) -> None:
        """Ensure find_comment_violations passes a comment with a blank line above it."""
        self.assertEqual(rules_by_line("x=1\n\n# Set z.\nz=3\n", language="shell"), [])

    def test_passes_managed_block_footer(self) -> None:
        """Ensure find_comment_violations passes the footer install.sh closes a managed rc-file block with."""
        source = "# Begin dot-star bootstrap.\nsource ~/x\n# End dot-star bootstrap.\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_passes_comment_opening_a_block(self) -> None:
        """Ensure find_comment_violations passes a comment as the first line of a function or branch."""
        source = "f() {\n    # Say hi.\n    echo hi\n    if x; then\n        # Say bye.\n        echo bye\n    fi\n}\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_passes_comment_heading_an_elif_arm(self) -> None:
        """Ensure find_comment_violations passes a comment flush above an `elif` arm."""
        source = "if a; then\n    x\n# Handle b.\nelif b; then\n    y\nfi\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_passes_comment_after_python_docstring_or_list_item(self) -> None:
        """Ensure find_comment_violations passes a comment after a docstring or inside a list."""
        source = 'def f() -> None:\n    """Do it."""\n    # Start.\n    x = [\n        "a",\n        # Explain b.\n        "b",\n    ]\n'

        self.assertEqual(rules_by_line(source, language="python"), [])

    def test_passes_comment_between_concatenated_string_pieces(self) -> None:
        """Ensure find_comment_violations passes a comment flush above a string piece inside parentheses."""
        source = 'x = re.compile(\n    r"a"\n    # Match b.\n    r"|b"\n)\n'

        self.assertEqual(rules_by_line(source, language="python"), [])

    def test_ignores_hash_lines_inside_strings_and_heredocs(self) -> None:
        """Ensure find_comment_violations ignores `#` lines inside a quoted program or a heredoc."""
        source = "x=1\njq '\n# not shell\n.a' f\ncat <<'JQ'\n# not shell either\nJQ\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_ignores_hash_lines_inside_python_docstring(self) -> None:
        """Ensure find_comment_violations ignores `#` lines inside a Python string."""
        source = 'x = 1\ny = """\n# not a comment\n"""\n'

        self.assertEqual(rules_by_line(source, language="python"), [])

    def test_skips_file_header(self) -> None:
        """Ensure find_comment_violations skips the block right under the shebang."""
        self.assertEqual(rules_by_line("#!/usr/bin/env bash\n# Do things.\nx=1\n", language="shell"), [])


class CapRuleTest(unittest.TestCase):
    """Test the word-cap rule."""

    def test_flags_long_prose_block(self) -> None:
        """Ensure find_comment_violations flags a comment block past the word cap."""
        prose = " ".join(["word"] * 40)
        source = f"x=1\n\n# {prose}\ny=2\n"

        self.assertEqual(rules_by_line(source, language="shell"), [(CAP_RULE, 3)])

    def test_skips_sample_lines(self) -> None:
        """Ensure find_comment_violations doesn't count indented samples or the line after a lead-in."""
        source = "x=1\n\n# Run this:\n# " + " ".join(["arg"] * 40) + "\n#     " + " ".join(["out"] * 40) + "\ny=2\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_skips_commented_out_code(self) -> None:
        """Ensure find_comment_violations doesn't count commented-out code written flush against the `#`."""
        code = "\n".join(["#echo " + " ".join(["arg"] * 10)] * 5)
        source = f"x=1\n\n# Keep the old loop for reference.\n{code}\ny=2\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_skips_function_header_with_brace_on_next_line(self) -> None:
        """Ensure find_comment_violations skips the comment under `{` on the line after the opener."""
        prose = " ".join(["word"] * 40)
        source = f"function g\n{{\n    # {prose}\n    echo hi\n}}\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])

    def test_skips_shell_function_header(self) -> None:
        """Ensure find_comment_violations skips the comment documenting a shell function."""
        prose = " ".join(["word"] * 40)
        source = f"f() {{\n    # {prose}\n    echo hi\n}}\n"

        self.assertEqual(rules_by_line(source, language="shell"), [])


if __name__ == "__main__":
    unittest.main()
