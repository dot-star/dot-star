#!/usr/bin/env python3
"""
Tests for check_output_style: which replies the Output rules send back.

Covers each rule in `check_output_style_rules` directly and the stdin/stdout
decision contract the hook exposes to Claude Code.
"""

import json
import os
import secrets
import shutil
import subprocess
import tempfile
import unittest
from collections.abc import Mapping
from pathlib import Path

from check_output_style import objective_needs_reminder
from check_output_style_rules import BLOCK
from check_output_style_rules import REPORT
from check_output_style_rules import RULE_DESCRIPTIONS
from check_output_style_rules import RULE_MODES
from check_output_style_rules import Hit
from check_output_style_rules import claims_clipboard_copy
from check_output_style_rules import display_width
from check_output_style_rules import expected_article
from check_output_style_rules import find_hits
from check_output_style_rules import find_text_hits
from check_output_style_rules import has_bang_in_double_quotes
from check_output_style_rules import is_print_mode
from check_output_style_rules import prefixes_collide
from check_output_style_rules import split_by_mode
from check_output_style_rules import to_prose
from check_output_style_rules import turn_ran_pbcopy

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "check_output_style.py")

USER_PROMPT = {"type": "user", "message": {"content": "next"}}
QUEUE_OPERATION = {"type": "queue-operation", "operation": "enqueue"}

EM_DASH = chr(0x2014)
ELLIPSIS = chr(0x2026)
CIRCLED_ONE = chr(0x2460)


def rules_hit(text: str) -> set[str]:
    """
    Returns the ids of every rule a reply breaks on its own text.

    :param text: Reply text.
    :return: Rule ids with at least one hit.
    """
    return {hit.rule for hit in find_text_hits(text=text)}


class ToProseTest(unittest.TestCase):
    """Test the `to_prose` function."""

    def test_drops_fences_spans_and_blockquotes(self) -> None:
        """Ensure to_prose drops fenced blocks, inline code and blockquote lines."""
        text = "keep this\n  ```\n  drop fence\n  ```\n> drop quote\nkeep `drop span` too"
        prose = to_prose(text=text)
        self.assertIn("keep this", prose)
        self.assertIn("too", prose)
        self.assertNotIn("drop", prose)


class CharacterRulesTest(unittest.TestCase):
    """Test the banned-character and banned-word rules."""

    def test_flags_banned_characters_in_prose(self) -> None:
        """Ensure find_text_hits flags an em dash, an ellipsis and a circled digit in prose."""
        cases = {
            f"Shipped {EM_DASH} done.": "em_dash",
            f"Waiting{ELLIPSIS}": "ellipsis_character",
            f"Step {CIRCLED_ONE} runs first.": "circled_digit",
            "Use &lt;name&gt; here.": "html_entity",
        }
        for text, rule in cases.items():
            with self.subTest(text=text):
                self.assertIn(rule, rules_hit(text=text))

    def test_flags_banned_characters_in_code_too(self) -> None:
        """Ensure find_text_hits flags an em dash in a drafted command inside a fence or a tilde fence."""
        for text in (f'```\ngit commit -m "Fix {EM_DASH} thing"\n```', f"~~~\nfoo {EM_DASH} bar\n~~~"):
            with self.subTest(text=text):
                self.assertIn("em_dash", rules_hit(text=text))

    def test_skips_banned_characters_named_or_quoted(self) -> None:
        """Ensure find_text_hits skips an em dash named alone in a code span or sitting in a blockquote."""
        for text in (f"Never type `{EM_DASH}` anywhere.", f"> You wrote: a {EM_DASH} b"):
            with self.subTest(text=text):
                self.assertNotIn("em_dash", rules_hit(text=text))

    def test_flags_do_not(self) -> None:
        """Ensure find_text_hits flags a spelled-out do not opening a sentence, line or list item."""
        for text in (
            "Do not push yet.",
            "Do NOT push yet.",
            "Wait. Do not push.",
            "- do not push",
            "**Do not** push",
            "1) Do not push",
            "Then do not merge.",
        ):
            with self.subTest(text=text):
                self.assertIn("do_not", rules_hit(text=text))

    def test_skips_do_not_mid_sentence(self) -> None:
        """Ensure find_text_hits skips a do not that is a statement rather than an imperative."""
        self.assertNotIn("do_not", rules_hit(text="I do not know yet."))

    def test_flags_leak_but_not_a_quoted_mention(self) -> None:
        """Ensure find_text_hits flags the word leak but skips it quoted as a word."""
        self.assertIn("leak_word", rules_hit(text="The hook leaks the id."))
        self.assertNotIn("leak_word", rules_hit(text='Never write "leak" in prose.'))

    def test_flags_elided_path_only_between_segments(self) -> None:
        """Ensure find_text_hits flags an elided path but skips a bare quoted pattern."""
        self.assertIn("elided_path", rules_hit(text="Wrote `/tmp/.../foo.md` for you."))
        self.assertNotIn("elided_path", rules_hit(text="Avoid `/.../` in paths."))
        self.assertNotIn("elided_path", rules_hit(text="> see /Users/foo/.../bar.md"))

    def test_flags_banned_shorthand_only_as_a_word(self) -> None:
        """Ensure find_text_hits flags a standalone cb or wt but skips a bracket label and a path."""
        self.assertIn("banned_shorthand", rules_hit(text="Copied it to cb."))
        self.assertIn("banned_shorthand", rules_hit(text="Made a new wt for it."))
        self.assertNotIn("banned_shorthand", rules_hit(text="Reply **`[cb]`** to copy."))
        self.assertNotIn("banned_shorthand", rules_hit(text="Edit tools/wt/run.sh now."))

    def test_flags_hotkey_glyph_beside_name(self) -> None:
        """Ensure find_text_hits flags a glyph beside its key name but passes the glyph in parentheses."""
        self.assertIn("hotkey_glyph_beside_name", rules_hit(text="Press ⌥ Option + D."))
        self.assertNotIn("hotkey_glyph_beside_name", rules_hit(text="Press Option(⌥) + D."))


class CountHeadingTest(unittest.TestCase):
    """Test the count-in-heading rule."""

    def test_flags_spelled_count_in_heading_or_lead_in(self) -> None:
        """Ensure find_text_hits flags a heading or bold lead-in that counts its list."""
        for text in (
            "**Four lines every option answers**",
            "## Three checks",
            "- **Two rules** below",
            "1. **Three findings**",
        ):
            with self.subTest(text=text):
                self.assertIn("count_in_heading", rules_hit(text=text))

    def test_skips_digit_quantity_and_plain_prose(self) -> None:
        """Ensure find_text_hits skips a bolded digit quantity and a count in running prose."""
        for text in (
            "- **4 sets** chill one round.",
            "I found three checks.",
            "**Two days ago the deploy broke.** Then it recovered.",
        ):
            with self.subTest(text=text):
                self.assertNotIn("count_in_heading", rules_hit(text=text))


class ExpectedArticleTest(unittest.TestCase):
    """Test the `expected_article` function."""

    def test_reads_bare_tokens_as_letter_names(self) -> None:
        """Ensure expected_article picks an for a bare letter whose name opens on a vowel sound."""
        self.assertEqual(expected_article(prefix="x", remainder=""), "an")
        self.assertEqual(expected_article(prefix="f", remainder=""), "an")
        self.assertEqual(expected_article(prefix="c", remainder=""), "a")
        self.assertEqual(expected_article(prefix="8", remainder=""), "an")

    def test_reads_tokens_with_a_remainder_as_words(self) -> None:
        """Ensure expected_article picks by the spoken word when a remainder follows the bracket."""
        self.assertEqual(expected_article(prefix="f", remainder="old"), "a")
        self.assertEqual(expected_article(prefix="a", remainder="dd"), "an")
        self.assertIsNone(expected_article(prefix="u", remainder="ndo"))
        self.assertEqual(expected_article(prefix="o", remainder="nce"), "a")
        self.assertEqual(expected_article(prefix="o", remainder="nly"), "an")

    def test_flags_mismatch_in_prose_but_not_in_code(self) -> None:
        """Ensure find_text_hits flags a wrong article in prose but skips one quoted in a code span."""
        self.assertIn("a_an_before_bracket", rules_hit(text="Offer a **`[x]`** row."))
        self.assertNotIn("a_an_before_bracket", rules_hit(text="Offer an **`[x]`** row."))
        self.assertNotIn("a_an_before_bracket", rules_hit(text="Bad: `a [x]` reads wrong."))
        self.assertNotIn("a_an_before_bracket", rules_hit(text="Write `a [x] row` or `use a [x] here`."))
        self.assertNotIn("a_an_before_bracket", rules_hit(text="> Offer a **`[x]`** row."))


class DateRuleTest(unittest.TestCase):
    """Test the date-without-weekday rule."""

    def test_flags_bare_dates(self) -> None:
        """Ensure find_text_hits flags a month-day or ISO date with no weekday in prose."""
        for text in ("It landed Aug 15.", "It landed 2026-08-15."):
            with self.subTest(text=text):
                self.assertIn("date_without_weekday", rules_hit(text=text))

    def test_passes_iso_dates_in_file_names(self) -> None:
        """Ensure find_text_hits passes an ISO date inside a bare path or file name, which keeps ISO."""
        for text in ("Saved logs/2026-12-06.md here.", "Wrote 2026-12-06.json today.", "Open /a/2026-12-06/b now."):
            with self.subTest(text=text):
                self.assertNotIn("date_without_weekday", rules_hit(text=text))

    def test_flags_iso_dates_closing_a_sentence_or_parenthetical(self) -> None:
        """Ensure find_text_hits still flags a prose ISO date followed by punctuation."""
        for text in ("It landed on 2026-12-06.", "It landed (2026-12-06), then shipped."):
            with self.subTest(text=text):
                self.assertIn("date_without_weekday", rules_hit(text=text))

    def test_passes_dates_with_weekdays_and_code(self) -> None:
        """Ensure find_text_hits passes a weekday-led date, a date in code and a word like Marking."""
        for text in (
            "It landed Sat, Aug 15.",
            "It landed Thu, 2026-08-13.",
            "See `2026-08-15.log`.",
            "Marking 3 done.",
        ):
            with self.subTest(text=text):
                self.assertNotIn("date_without_weekday", rules_hit(text=text))


class AndJoinsTwoTest(unittest.TestCase):
    """Test the `, and` rule."""

    def test_flags_comma_before_and_joining_two(self) -> None:
        """Ensure find_text_hits flags a comma before and joining two clauses or items."""
        for text in ("Do X, and do Y.", "A does X, and B does Y.", "Do X once, and do Y."):
            with self.subTest(text=text):
                self.assertIn("and_joins_two", rules_hit(text=text))

    def test_passes_a_list_of_three(self) -> None:
        """Ensure find_text_hits passes a serial comma closing a list of three or more."""
        for text in ("Add X, Y, and Z.", "Read 1,000 rows and stop.", "Do X and do Y."):
            with self.subTest(text=text):
                self.assertNotIn("and_joins_two", rules_hit(text=text))

    def test_is_report_only(self) -> None:
        """Ensure RULE_MODES logs a comma before a lone and rather than blocking on it."""
        self.assertEqual(RULE_MODES["and_joins_two"], REPORT)


class ThousandsRuleTest(unittest.TestCase):
    """Test the ungrouped-thousands rule."""

    def test_flags_ungrouped_number(self) -> None:
        """Ensure find_text_hits flags a five-digit count with no comma."""
        self.assertIn("ungrouped_thousands", rules_hit(text="It took 3725 seconds."))

    def test_passes_identifiers(self) -> None:
        """Ensure find_text_hits passes a year, a grouped number, a port and a PR number."""
        for text in ("Back in 2024 it ran.", "It took 3,725 seconds.", "Serve on port 8000.", "See #1234 for it."):
            with self.subTest(text=text):
                self.assertNotIn("ungrouped_thousands", rules_hit(text=text))

    def test_is_report_only(self) -> None:
        """Ensure RULE_MODES logs ungrouped numbers rather than blocking on them."""
        self.assertEqual(RULE_MODES["ungrouped_thousands"], REPORT)


class BangRuleTest(unittest.TestCase):
    """Test the `!` in double quotes rule."""

    def test_has_bang_in_double_quotes(self) -> None:
        """Ensure has_bang_in_double_quotes flags only a `!` zsh would expand inside double quotes."""
        self.assertTrue(has_bang_in_double_quotes(command='echo "Done!"'))
        self.assertFalse(has_bang_in_double_quotes(command="echo 'Done!'"))
        self.assertFalse(has_bang_in_double_quotes(command='echo "a != b"'))
        self.assertFalse(has_bang_in_double_quotes(command="echo \"${label}\"'!'"))

    def test_flags_handed_commands_only(self) -> None:
        """Ensure find_text_hits flags a bang line or a clipboard fence but skips other code."""
        self.assertIn("bang_in_double_quotes", rules_hit(text='Run `! echo "Hi!"` now.'))
        handed = '📎 **Copied to your clipboard:**\n```\necho "Hi!"\n```'
        self.assertIn("bang_in_double_quotes", rules_hit(text=handed))
        shown = 'The script does this:\n```\necho "Hi!"\n```'
        self.assertNotIn("bang_in_double_quotes", rules_hit(text=shown))


class MenuRulesTest(unittest.TestCase):
    """Test the bracket menu rules."""

    def test_prefixes_collide(self) -> None:
        """Ensure prefixes_collide flags a shared first letter but exempts a row's own sub-options."""
        self.assertTrue(prefixes_collide(first="r", second="re"))
        self.assertTrue(prefixes_collide(first="d", second="D"))
        self.assertFalse(prefixes_collide(first="cl", second="co"))
        self.assertFalse(prefixes_collide(first="c", second="c2"))
        self.assertFalse(prefixes_collide(first="x", second="xx"))
        self.assertFalse(prefixes_collide(first="c", second="cu"))
        self.assertFalse(prefixes_collide(first="c", second="cu1"))
        self.assertTrue(prefixes_collide(first="c", second="cut"))
        self.assertFalse(prefixes_collide(first="x", second="xN"))

    def test_flags_c_not_commit(self) -> None:
        """Ensure find_text_hits flags a `[c]` option that isn't commit."""
        self.assertIn("menu_c_not_commit", rules_hit(text="  📦 **`[c]ommit-only fold`** (fold it)"))
        self.assertNotIn("menu_c_not_commit", rules_hit(text="  💾 **`[c]ommit`** (commit it)"))

    def test_display_width_counts_emoji_wide(self) -> None:
        """Ensure display_width counts a wide emoji, a selector-made emoji and a narrow pictograph as two cells."""
        self.assertEqual(display_width(text="☕"), 2)
        self.assertEqual(display_width(text="\U0001f6e0\ufe0f"), 2)
        self.assertEqual(display_width(text="\U0001f53d"), 2)
        self.assertEqual(display_width(text="ab"), 2)

    def test_flags_ragged_parentheticals(self) -> None:
        """Ensure find_text_hits flags a menu whose parentheticals don't share one column."""
        ragged = "  ⚡ **`[n]ow`** (do it)\n  📋 **`[b]ank`** (bank it)"
        self.assertIn("menu_paren_misaligned", rules_hit(text=ragged))

    def test_keeps_a_menu_together_across_its_draft_tree(self) -> None:
        """Ensure find_text_hits compares options on both sides of a subject-draft tree."""
        menu = "  💾 **`[c]ommit`**  (commit)\n  　　 └─ **`[c1]`** Fix it\n  📎 **`[cb]`**      (copy)"
        self.assertIn("menu_letter_collision", rules_hit(text=menu))

    def test_keeps_a_menu_together_across_a_label_row(self) -> None:
        """Ensure find_text_hits compares options on both sides of an unbracketed label row."""
        menu = (
            "  🛠️ **`[i]terate`** (keep going)\n"
            "  🔧 implement\n"
            "  　　 └─ **`[im1]`** (fix the cause)\n"
            "  🏁 **`[L]and`** (tear down)"
        )
        self.assertIn("menu_paren_misaligned", rules_hit(text=menu))

    def test_passes_tree_row_repeating_its_parent_letter(self) -> None:
        """Ensure find_text_hits passes fold's own `[f]` row under `[f]old` but flags the letter on a later row."""
        menu = (
            "  📦 **`[f]old`**    (amend into HEAD)\n"
            "  　　 ├─ **`[f]`**  Add search box (♻️ same subject, still fits)\n"
            "  　　 └─ **`[f4]`** Add toolbar search box\n"
            "  🔧 **`[f]ix`**     (fix it)"
        )
        snippets = [hit.snippet for hit in find_text_hits(text=menu) if hit.rule == "menu_letter_collision"]
        self.assertEqual(len(snippets), 2)
        self.assertTrue(all(snippet.endswith("vs [f]ix") for snippet in snippets))

    def test_passes_aligned_menu_with_doubled_close_row(self) -> None:
        """Ensure find_text_hits passes an aligned menu, the doubled-emoji close row included."""
        aligned = (
            "  🛠\ufe0f **`[i]terate`** (keep going)\n"
            "  🧨 **`[x]`**       (close)\n"
            "  🧨🧨 **`[xx]`**    (close as-is)"
        )
        hit_rules = rules_hit(text=aligned)
        self.assertNotIn("menu_paren_misaligned", hit_rules)
        self.assertNotIn("menu_letter_collision", hit_rules)


class ClipboardRuleTest(unittest.TestCase):
    """Test the clipboard-claim rule."""

    def test_claims_clipboard_copy(self) -> None:
        """Ensure claims_clipboard_copy reads the notice but skips a quoted mention and code."""
        self.assertTrue(claims_clipboard_copy(text="📎 **Copied to your clipboard:**"))
        self.assertFalse(claims_clipboard_copy(text='A "Copied to your clipboard" claim needs pbcopy.'))
        self.assertFalse(claims_clipboard_copy(text="`Copied to your clipboard`"))

    def test_turn_ran_pbcopy_reads_only_the_current_turn(self) -> None:
        """Ensure turn_ran_pbcopy counts a pbcopy after the latest prompt and ignores an earlier turn's."""
        pbcopy = {
            "type": "assistant",
            "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {"command": "printf x | pbcopy"}}]},
        }
        prompt = {"type": "user", "message": {"content": "next"}}
        tool_result = {"type": "user", "message": {"content": [{"type": "tool_result", "content": "ok"}]}}
        self.assertTrue(turn_ran_pbcopy(entries=[prompt, pbcopy, tool_result]))
        self.assertFalse(turn_ran_pbcopy(entries=[pbcopy, tool_result, prompt]))

    def test_find_hits_folds_in_turn_state(self) -> None:
        """Ensure find_hits adds the clipboard and objective hits from the state the hook gathered."""
        text = "📎 **Copied to your clipboard:**"
        rules = {hit.rule for hit in find_hits(text=text, ran_pbcopy=False, objective_missing=True)}
        self.assertEqual(rules, {"clipboard_claim_without_pbcopy", "objective_missing"})
        self.assertEqual(find_hits(text=text, ran_pbcopy=True, objective_missing=False), [])


class PrintModeTest(unittest.TestCase):
    """Test the `is_print_mode` function."""

    def test_reads_the_first_event(self) -> None:
        """Ensure is_print_mode reads a queue operation first as print mode and a user prompt first as a chat."""
        self.assertTrue(is_print_mode(entries=[QUEUE_OPERATION, USER_PROMPT]))
        self.assertFalse(is_print_mode(entries=[{"type": "summary"}, USER_PROMPT, QUEUE_OPERATION]))

    def test_reads_an_empty_transcript_as_a_chat(self) -> None:
        """Ensure is_print_mode fails toward checking when the transcript holds no events yet."""
        self.assertFalse(is_print_mode(entries=[]))


class ModesTest(unittest.TestCase):
    """Test the rule modes and the split by mode."""

    def test_only_listed_rules_are_report_only(self) -> None:
        """Ensure RULE_MODES logs only ungrouped numbers and comma-and, blocking on every other rule."""
        reported = {rule for rule, mode in RULE_MODES.items() if mode == REPORT}
        self.assertEqual(reported, {"and_joins_two", "ungrouped_thousands"})

    def test_every_rule_has_a_mode(self) -> None:
        """Ensure RULE_MODES names a block or report mode for every described rule."""
        self.assertEqual(set(RULE_MODES), set(RULE_DESCRIPTIONS))
        self.assertTrue(set(RULE_MODES.values()) <= {BLOCK, REPORT})

    def test_split_by_mode(self) -> None:
        """Ensure split_by_mode separates blocking hits from report-only ones."""
        blocking, reported = split_by_mode(
            hits=[Hit(rule="em_dash", snippet="a"), Hit(rule="ungrouped_thousands", snippet="b")],
            modes=RULE_MODES,
        )
        self.assertEqual([hit.rule for hit in blocking], ["em_dash"])
        self.assertEqual([hit.rule for hit in reported], ["ungrouped_thousands"])


class ObjectiveReminderTest(unittest.TestCase):
    """Test the `objective_needs_reminder` function."""

    def test_reminds_once_when_objective_missing(self) -> None:
        """Ensure objective_needs_reminder fires while the objective is missing and stops after the marker."""
        with tempfile.TemporaryDirectory() as directory:
            session_dir = Path(directory)
            self.assertTrue(objective_needs_reminder(session_dir=session_dir))
            (session_dir / "objective_reminded").touch()
            self.assertFalse(objective_needs_reminder(session_dir=session_dir))

    def test_quiet_when_objective_written_or_no_dir(self) -> None:
        """Ensure objective_needs_reminder stays quiet once the objective exists or without a session dir."""
        with tempfile.TemporaryDirectory() as directory:
            session_dir = Path(directory)
            (session_dir / "objective").write_text("Do thing\n", encoding="utf-8")
            self.assertFalse(objective_needs_reminder(session_dir=session_dir))
        self.assertFalse(objective_needs_reminder(session_dir=None))


class HookContractTest(unittest.TestCase):
    """Test the stdin/stdout decision contract of `check_output_style.py`."""

    def setUp(self) -> None:
        """Writes a chat transcript (a user prompt first) for the hook to read."""
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.chat_transcript = Path(directory.name) / "chat.jsonl"
        self.chat_transcript.write_text(json.dumps(USER_PROMPT) + "\n", encoding="utf-8")
        self.print_transcript = Path(directory.name) / "print.jsonl"
        self.print_transcript.write_text(json.dumps(QUEUE_OPERATION) + "\n", encoding="utf-8")

    def run_hook(
        self,
        payload: Mapping[str, object],
        transcript: Path,
    ) -> str:
        """
        Returns what the hook prints for a payload read against a transcript.

        :param payload: Stop hook payload, without its transcript path.
        :param transcript: Transcript file the payload points at.
        :return: The hook's stdout.
        """
        completed = subprocess.run(
            [HOOK_PATH],
            input=json.dumps({**payload, "transcript_path": str(transcript)}),
            capture_output=True,
            text=True,
            check=True,
        )
        return completed.stdout

    def test_blocks_on_a_blocking_hit(self) -> None:
        """Ensure the hook prints a block decision naming the rule for a reply with an em dash."""
        output = self.run_hook(
            payload={"last_assistant_message": f"Done {EM_DASH} shipped."},
            transcript=self.chat_transcript,
        )
        decision = json.loads(output)
        self.assertEqual(decision["decision"], "block")
        self.assertIn("em dash", decision["reason"])

    def test_block_carries_padded_menu_rows(self) -> None:
        """Ensure the hook's block reason holds the ragged menu whole, padded, and leaves an aligned menu out."""
        reply_lines = [
            "  ⚡ **`[n]ow`** (do it)",
            "  ☕ **`[d]iscuss`** (talk)",
            "",
            "  📋 **`[b]ank`** (bank it)",
        ]
        output = self.run_hook(
            payload={"last_assistant_message": "\n".join(reply_lines)},
            transcript=self.chat_transcript,
        )
        copy_block = json.loads(output)["reason"].split("ready to copy:")[1]
        self.assertIn("  ⚡ **`[n]ow`**     (do it)\n  ☕ **`[d]iscuss`** (talk)\n", copy_block)
        self.assertNotIn("[b]ank", copy_block)

    def test_silent_on_clean_reply_report_hits_and_reruns(self) -> None:
        """Ensure the hook stays silent on a clean reply, a report-only hit and a re-run after a block."""
        for payload in (
            {"last_assistant_message": "All set."},
            {"last_assistant_message": "It took 3725 seconds."},
            {"last_assistant_message": f"Done {EM_DASH} shipped.", "stop_hook_active": True},
        ):
            with self.subTest(payload=payload):
                self.assertEqual(self.run_hook(payload=payload, transcript=self.chat_transcript), "")

    def test_logs_a_report_hit_without_blocking(self) -> None:
        """Ensure the hook stays silent on a reply whose only hit is report-only and logs that hit to the session dir."""
        session_id = secrets.token_hex(4)[:7]
        session_dir = Path("/tmp/claude") / session_id
        session_dir.mkdir(parents=True)
        self.addCleanup(shutil.rmtree, session_dir)
        (session_dir / "objective").write_text("Test\n", encoding="utf-8")
        payload = {"last_assistant_message": "It took 3725 seconds.", "session_id": session_id}
        self.assertEqual(self.run_hook(payload=payload, transcript=self.chat_transcript), "")
        logged = [json.loads(line) for line in (session_dir / "output_style_hits.jsonl").read_text().splitlines()]
        self.assertEqual([(hit["rule"], hit["mode"]) for hit in logged], [("ungrouped_thousands", REPORT)])

    def test_silent_on_print_runs(self) -> None:
        """Ensure the hook stays silent on a print run and on a run that kept no transcript."""
        payload = {"last_assistant_message": f"Done {EM_DASH} shipped."}
        self.assertEqual(self.run_hook(payload=payload, transcript=self.print_transcript), "")
        missing = self.print_transcript.with_name("missing.jsonl")
        self.assertEqual(self.run_hook(payload=payload, transcript=missing), "")

    def test_checks_a_payload_without_a_transcript_path(self) -> None:
        """Ensure the hook still blocks when the payload names no transcript at all."""
        completed = subprocess.run(
            [HOOK_PATH],
            input=json.dumps({"last_assistant_message": f"Done {EM_DASH} shipped."}),
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(json.loads(completed.stdout)["decision"], "block")


if __name__ == "__main__":
    unittest.main()
