#!/usr/bin/env python3
"""Tests for style_rules_shell: which shell lines break the shell-style rules."""

import unittest

from style_rules_shell import CURL_RULE
from style_rules_shell import LOCAL_RULE
from style_rules_shell import ONE_LINER_RULE
from style_rules_shell import SUBSTITUTION_COMMENT_QUOTE_RULE
from style_rules_shell import blank_strings_comments_and_heredocs
from style_rules_shell import find_shell_violations


def rules_by_line(
    source: str,
) -> list[tuple[str, int]]:
    """
    Returns (rule, line) pairs for each finding in `source`.

    :param source: Shell source text.
    :return: Pairs in line order.
    """
    return [(finding.rule, finding.first_line) for finding in find_shell_violations(lines=source.splitlines())]


class LocalRuleTest(unittest.TestCase):
    """Test the one-declaration-per-`local` rule."""

    def test_flags_two_bare_names(self) -> None:
        """Ensure find_shell_violations flags `local` declaring two bare names."""
        self.assertEqual(rules_by_line("f() {\n    local foo bar\n}\n"), [(LOCAL_RULE, 2)])

    def test_flags_two_assignments(self) -> None:
        """Ensure find_shell_violations flags `local` carrying two assignments."""
        self.assertEqual(rules_by_line('f() {\n    local dir="$1" root="$2"\n}\n'), [(LOCAL_RULE, 2)])

    def test_passes_value_with_spaces_and_substitution(self) -> None:
        """Ensure find_shell_violations passes one name whose value holds spaces or a `$( ... )`."""
        source = 'f() {\n    local a="x y"\n    local b=$(foo bar)\n    local -r c=1\n}\n'

        self.assertEqual(rules_by_line(source), [])

    def test_ignores_local_inside_a_string(self) -> None:
        """Ensure find_shell_violations ignores a Lua `local` line inside a quoted program."""
        source = 'hs -c "\nlocal window = hs.window.focusedWindow()\n"\n'

        self.assertEqual(rules_by_line(source), [])


class CurlRuleTest(unittest.TestCase):
    """Test the `curl --user-agent` rule."""

    def test_flags_curl_without_user_agent(self) -> None:
        """Ensure find_shell_violations flags a continued `curl` that never sets the user agent."""
        source = 'curl \\\n    --fail \\\n    "${url}"\n'

        self.assertEqual(rules_by_line(source), [(CURL_RULE, 1)])

    def test_flags_curl_with_a_named_user_agent(self) -> None:
        """Ensure find_shell_violations flags a `curl` sending a user agent of its own instead of dropping the header."""
        source = 'curl \\\n    --fail \\\n    --user-agent "foo-install" \\\n    "${url}"\n'

        self.assertEqual(rules_by_line(source), [(CURL_RULE, 1)])

    def test_passes_curl_with_user_agent_on_a_later_line(self) -> None:
        """Ensure find_shell_violations passes a `curl` setting the user agent on a continued line."""
        source = 'curl \\\n    --fail \\\n    --user-agent "" \\\n    "${url}"\n'

        self.assertEqual(rules_by_line(source), [])

    def test_flags_indented_curl(self) -> None:
        """Ensure find_shell_violations flags a `curl` indented inside a function."""
        self.assertEqual(rules_by_line('g() {\n    curl --fail "${u}"\n}\n'), [(CURL_RULE, 2)])

    def test_ignores_curl_as_a_package_name(self) -> None:
        """Ensure find_shell_violations ignores a bare `curl` line inside a package array."""
        self.assertEqual(rules_by_line("packages=(\n    coreutils\n    curl\n)\n"), [])

    def test_ignores_curl_named_in_a_string(self) -> None:
        """Ensure find_shell_violations ignores `curl` mentioned inside an echo."""
        self.assertEqual(rules_by_line('echo "install curl first"\n'), [])


class AndOrRuleTest(unittest.TestCase):
    """Test the `&&`/`||` one-liner rule."""

    def test_flags_test_headed_chain_in_a_function(self) -> None:
        """Ensure find_shell_violations flags `[ ... ] && cmd` inside a function."""
        self.assertEqual(rules_by_line('f() {\n    [ -n "${s}" ] && s=1\n}\n'), [(ONE_LINER_RULE, 2)])

    def test_flags_fallback_command(self) -> None:
        """Ensure find_shell_violations flags an `||` handing off to a real command."""
        self.assertEqual(rules_by_line('f() {\n    git fetch || echo "offline"\n}\n'), [(ONE_LINER_RULE, 2)])

    def test_passes_fail_fast_tails(self) -> None:
        """Ensure find_shell_violations passes `|| return 1`, `|| exit` and `|| true`."""
        source = 'f() {\n    cd "${d}" || return 1\n    kill "${p}" || true\n    cd x || exit\n}\n'

        self.assertEqual(rules_by_line(source), [])

    def test_passes_conditions_and_substitutions(self) -> None:
        """Ensure find_shell_violations passes `&&` inside an `if`, a `[[ ]]` or a `$( ... )`."""
        source = (
            "f() {\n"
            "    if a && b; then\n"
            "        :\n"
            "    fi\n"
            '    [[ -n "${x}" && -n "${y}" ]]\n'
            '    name="$(git symbolic-ref HEAD || git rev-parse HEAD)"\n'
            "}\n"
        )

        self.assertEqual(rules_by_line(source), [])

    def test_passes_plain_sequence(self) -> None:
        """Ensure find_shell_violations passes a plain `&&` sequence of commands."""
        self.assertEqual(rules_by_line("f() {\n    mkdir a &&\n        touch a/b\n}\n"), [])

    def test_flags_chain_in_function_keyword_forms(self) -> None:
        """Ensure find_shell_violations sees `function name {` and a brace on the next line as functions."""
        source = "function g {\n    [ -n x ] && y=1\n}\nh()\n{\n    [ -n x ] && y=1\n}\n[ -n x ] && y=1\n"

        self.assertEqual(rules_by_line(source), [(ONE_LINER_RULE, 2), (ONE_LINER_RULE, 6)])

    def test_ignores_top_level_chain(self) -> None:
        """Ensure find_shell_violations ignores a one-liner outside any function."""
        self.assertEqual(rules_by_line("[ -f x ] && source x\n"), [])

    def test_ignores_awk_program_in_a_string(self) -> None:
        """Ensure find_shell_violations ignores `&&` inside a multi-line quoted awk program."""
        source = "f() {\n    awk '\n        !inside && ($0 in required) { print }\n    ' file\n}\n"

        self.assertEqual(rules_by_line(source), [])


class SubstitutionCommentQuoteRuleTest(unittest.TestCase):
    """Test the unmatched-quote-in-substitution-comment rule."""

    def test_flags_apostrophe_in_process_substitution_comment(self) -> None:
        """Ensure find_shell_violations flags an apostrophe in a comment inside `<( ... )`."""
        source = "cat <(\n    # Read the runtime's file.\n    echo hi\n)\n"

        self.assertEqual(rules_by_line(source), [(SUBSTITUTION_COMMENT_QUOTE_RULE, 2)])

    def test_flags_lone_double_quote_in_command_substitution_comment(self) -> None:
        """Ensure find_shell_violations flags a lone `"` in a comment inside a quoted `$( ... )`."""
        source = 'x="$(\n    # Read the "runtime file.\n    echo hi\n)"\n'

        self.assertEqual(rules_by_line(source), [(SUBSTITUTION_COMMENT_QUOTE_RULE, 2)])

    def test_passes_matched_quotes_in_substitution_comment(self) -> None:
        """Ensure find_shell_violations passes a comment whose quotes pair up inside `$( ... )`."""
        source = "x=$(\n    # Skip the 'runtime' and \"cache\" files.\n    echo hi\n)\n"

        self.assertEqual(rules_by_line(source), [])

    def test_passes_apostrophe_in_comment_outside_substitutions(self) -> None:
        """Ensure find_shell_violations passes an apostrophe in a comment after the substitution closes."""
        source = "x=$(\n    echo hi\n)\n# Read the runtime's file.\n"

        self.assertEqual(rules_by_line(source), [])

    def test_passes_apostrophe_in_heredoc_inside_substitution(self) -> None:
        """Ensure find_shell_violations passes a `#` line in a heredoc body, which bash never reads as a comment."""
        source = "x=$(\n    cat <<'EOF'\n# Read the runtime's file.\nEOF\n)\n"

        self.assertEqual(rules_by_line(source), [])

    def test_passes_after_arithmetic_closes(self) -> None:
        """Ensure find_shell_violations counts the parens of `$(( ))` so the substitution still closes."""
        source = "x=$(\n    echo $((1 + 2))\n)\n# Read the runtime's file.\n"

        self.assertEqual(rules_by_line(source), [])


class BlankStringsTest(unittest.TestCase):
    """Test the `blank_strings_comments_and_heredocs` function."""

    def test_escaped_quote_outside_quotes_opens_nothing(self) -> None:
        """Ensure find_shell_violations still checks lines after `it\\'s` and `$'...\\'...'`."""
        source = "f() {\n    echo it\\'s\n    echo $'a\\'b'\n    local a b\n}\n"

        self.assertEqual(rules_by_line(source), [(LOCAL_RULE, 4)])

    def test_left_shift_is_not_a_heredoc(self) -> None:
        """Ensure blank_strings_comments_and_heredocs reads `<<` inside `$(( ))` as a shift."""
        text = "x=$((a<<b))\nlocal a b"

        self.assertEqual(blank_strings_comments_and_heredocs(text=text, keep_comments=False), text)

    def test_keeps_line_count_through_heredoc(self) -> None:
        """Ensure blank_strings_comments_and_heredocs keeps one output line per input line."""
        text = "cat <<'EOF'\nlocal a b\nEOF\necho done"

        blanked = blank_strings_comments_and_heredocs(text=text, keep_comments=False)

        self.assertEqual(blanked.split("\n"), ["cat <<'EOF'", "", "", "echo done"])

    def test_leaves_here_string_alone(self) -> None:
        """Ensure blank_strings_comments_and_heredocs doesn't read `<<<` as a heredoc."""
        text = "read -r x <<<word\necho done"

        blanked = blank_strings_comments_and_heredocs(text=text, keep_comments=False)

        self.assertEqual(blanked, text)

    def test_nests_quotes_inside_a_quoted_command_substitution(self) -> None:
        """Ensure an apostrophe inside `"$(cmd "...")"` never opens a quote that swallows the next lines."""
        text = 'x="$(ask "File \\"${f}\\" doesn\'t exist")"\n# note\n'

        blanked = blank_strings_comments_and_heredocs(text=text, keep_comments=True)

        self.assertEqual(blanked.split("\n")[1], "# note")

    def test_returns_to_the_quote_after_a_substitution(self) -> None:
        """Ensure text after a quoted `$( )` is blanked as part of the same string."""
        text = 'echo "$(date) # not a comment"'

        self.assertEqual(blank_strings_comments_and_heredocs(text=text, keep_comments=False), 'echo "$(date)"')

    def test_keeps_comments_when_asked(self) -> None:
        """Ensure blank_strings_comments_and_heredocs leaves a comment in place when keep_comments is True."""
        text = 'echo "a # b" # note'

        self.assertEqual(blank_strings_comments_and_heredocs(text=text, keep_comments=True), 'echo "" # note')
        self.assertEqual(blank_strings_comments_and_heredocs(text=text, keep_comments=False), 'echo "" ')


if __name__ == "__main__":
    unittest.main()
