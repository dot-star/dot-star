#!/usr/bin/env python3
"""
Tests for reload_hammerspoon_when_lua_edited: which edits hold the reload and which console lines report a failed load.

The reload itself needs a running Hammerspoon, so the hook test covers only
payloads that must never reach it.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from reload_hammerspoon_when_lua_edited_rules import add_to_hold
from reload_hammerspoon_when_lua_edited_rules import console_lines_after
from reload_hammerspoon_when_lua_edited_rules import error_lines
from reload_hammerspoon_when_lua_edited_rules import is_live_hammerspoon_lua
from reload_hammerspoon_when_lua_edited_rules import load_finished
from reload_hammerspoon_when_lua_edited_rules import reload_report
from reload_hammerspoon_when_lua_edited_rules import take_hold

HOOK_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "reload_hammerspoon_when_lua_edited.py")

MARKER = "claude-reload-1234567890abcdef"

CONSOLE = """2026-01-02 10:00:00: -- Loading extension: wifi
2026-01-02 10:00:01: *** ERROR: /old/init.lua:3: stale error
2026-01-02 10:00:05: -- Done.
claude-reload-1234567890abcdef
2026-01-02 10:00:05: -- Loading extension: keycodes
2026-01-02 10:00:05: *** ERROR: /foo/dots.lua:12: attempt to index a nil value
stack traceback:
\t[C]: in ?
2026-01-02 10:00:06: -- Done."""


class IsLiveHammerspoonLuaTest(unittest.TestCase):
    """Test the `is_live_hammerspoon_lua` function."""

    def setUp(self) -> None:
        """Create a stand-in live directory with one module."""
        self.scratch = tempfile.TemporaryDirectory()
        self.live_root = os.path.join(os.path.realpath(self.scratch.name), "hammerspoon")
        os.mkdir(self.live_root)

    def tearDown(self) -> None:
        """Remove the stand-in directory."""
        self.scratch.cleanup()

    def test_accepts_a_live_module(self) -> None:
        """Ensure is_live_hammerspoon_lua accepts a Lua file under the live directory."""
        self.assertTrue(is_live_hammerspoon_lua(os.path.join(self.live_root, "dots.lua"), live_root=self.live_root))

    def test_rejects_a_worktree_copy(self) -> None:
        """Ensure is_live_hammerspoon_lua rejects a Lua file outside the live directory."""
        self.assertFalse(
            is_live_hammerspoon_lua("/r/foo/.claude/worktrees/bar/tools/hammerspoon/dots.lua", live_root=self.live_root)
        )

    def test_rejects_a_non_lua_file(self) -> None:
        """Ensure is_live_hammerspoon_lua rejects a non-Lua file in the live directory."""
        self.assertFalse(is_live_hammerspoon_lua(os.path.join(self.live_root, "README.md"), live_root=self.live_root))

    def test_rejects_a_sibling_with_a_shared_prefix(self) -> None:
        """Ensure is_live_hammerspoon_lua rejects a directory whose name only starts like the live one."""
        self.assertFalse(is_live_hammerspoon_lua(self.live_root + "_old/dots.lua", live_root=self.live_root))


class ConsoleLinesAfterTest(unittest.TestCase):
    """Test the `console_lines_after` function."""

    def test_keeps_lines_from_the_marker_on(self) -> None:
        """Ensure console_lines_after drops an earlier reload's lines stamped in the same second."""
        lines = console_lines_after(CONSOLE, marker=MARKER)
        self.assertEqual(lines[0], "2026-01-02 10:00:05: -- Loading extension: keycodes")

    def test_keeps_unstamped_continuations(self) -> None:
        """Ensure console_lines_after keeps a traceback line printed after the marker."""
        lines = console_lines_after(CONSOLE, marker=MARKER)
        self.assertIn("stack traceback:", lines)

    def test_waits_while_the_marker_is_missing(self) -> None:
        """Ensure console_lines_after returns nothing before the marker shows up."""
        self.assertEqual(console_lines_after("2026-01-02 10:00:05: -- Done.", marker=MARKER), [])

    def test_ignores_an_earlier_done_in_the_same_second(self) -> None:
        """Ensure an earlier reload's finish line never ends the wait for this one."""
        lines = console_lines_after(CONSOLE, marker=MARKER)
        self.assertEqual(lines.count("2026-01-02 10:00:05: -- Done."), 0)


class ErrorLinesTest(unittest.TestCase):
    """Test the `error_lines` and `load_finished` functions."""

    def test_finds_only_errors_since_the_reload(self) -> None:
        """Ensure error_lines skips the stale error from before the reload."""
        lines = console_lines_after(CONSOLE, marker=MARKER)
        errors = error_lines(lines)
        self.assertEqual(len(errors), 2)
        self.assertNotIn("stale", "".join(errors))

    def test_reports_a_clean_load_as_finished(self) -> None:
        """Ensure load_finished reads `-- Done.` as the end of a clean load."""
        self.assertTrue(load_finished(["2026-01-02 10:00:06: -- Done."]))

    def test_waits_while_loading(self) -> None:
        """Ensure load_finished keeps waiting while modules still load."""
        self.assertFalse(load_finished(["2026-01-02 10:00:05: -- Loading extension: wifi"]))


class ReloadReportTest(unittest.TestCase):
    """Covers reload_report: clean, failed, unfinished and unanswered loads."""

    def test_stays_silent_for_a_clean_finished_load(self) -> None:
        self.assertIsNone(reload_report(["init.lua"], ["-- Loading extension: wifi", "-- Done."]))

    def test_reports_errors_from_a_load_that_never_finished(self) -> None:
        report = reload_report(["init.lua"], ["*** ERROR: /a/init.lua:3: boom"])
        self.assertIn("/a/init.lua:3: boom", report or "")

    def test_reports_a_timed_out_load_as_unconfirmed(self) -> None:
        self.assertIn("unconfirmed", reload_report(["init.lua"], ["-- Loading extension: wifi"]) or "")

    def test_reports_an_unanswered_console_as_unconfirmed(self) -> None:
        self.assertIn("unconfirmed", reload_report(["init.lua"], None) or "")

    def test_names_every_edited_file(self) -> None:
        """Ensure reload_report names each file the reply edited when the load fails."""
        report = reload_report(["/a/foo.lua", "/a/bar.lua"], ["*** ERROR: /a/foo.lua:3: boom"])
        self.assertIn("/a/foo.lua, /a/bar.lua", report or "")


class HoldTest(unittest.TestCase):
    """Test the `add_to_hold` and `take_hold` functions."""

    def setUp(self) -> None:
        """Point at a hold file inside a session dir that doesn't exist yet."""
        self.scratch = tempfile.TemporaryDirectory()
        self.hold_path = Path(self.scratch.name) / "1234567" / "hammerspoon_reload_hold"

    def tearDown(self) -> None:
        """Remove the scratch directory."""
        self.scratch.cleanup()

    def test_records_each_file_once(self) -> None:
        """Ensure add_to_hold lists a file edited twice in one reply only once."""
        add_to_hold(self.hold_path, file_path="/a/foo.lua")
        add_to_hold(self.hold_path, file_path="/a/bar.lua")
        add_to_hold(self.hold_path, file_path="/a/foo.lua")
        self.assertEqual(take_hold(self.hold_path), ["/a/foo.lua", "/a/bar.lua"])

    def test_releases_the_hold(self) -> None:
        """Ensure take_hold removes the hold, so the next reply starts unheld."""
        add_to_hold(self.hold_path, file_path="/a/foo.lua")
        take_hold(self.hold_path)
        self.assertFalse(self.hold_path.exists())

    def test_returns_none_without_a_hold(self) -> None:
        """Ensure take_hold returns None when the reply edited no live module."""
        self.assertIsNone(take_hold(self.hold_path))


class HookContractTest(unittest.TestCase):
    """Test the hook's stdin/stdout contract on payloads that must not hold or reload."""

    # Name a session whose dir no real session uses, so the hook never touches a live hold.
    SESSION_ID = "00000000-0000-0000-0000-000000000000"

    def run_hook(
        self,
        payload: dict[str, object],
    ) -> str:
        """
        Runs the hook on a payload.

        :param payload: Hook payload (e.g. a PreToolUse Edit or a Stop).
        :return: The hook's stdout.
        """
        result = subprocess.run(
            [
                sys.executable,
                HOOK_PATH,
            ],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout

    def edit_payload(
        self,
        file_path: str,
    ) -> dict[str, object]:
        """
        Builds a PreToolUse payload for an Edit of a file.

        :param file_path: Edited file.
        :return: The payload.
        """
        return {
            "hook_event_name": "PreToolUse",
            "session_id": self.SESSION_ID,
            "tool_input": {"file_path": file_path, "new_string": "x", "old_string": "y"},
            "tool_name": "Edit",
        }

    def hold_path(self) -> Path:
        """Returns the hold file the hook would write for this test's session."""
        return Path("/tmp/claude") / self.SESSION_ID[:7] / "hammerspoon_reload_hold"

    def test_skips_the_hold_for_a_worktree_lua_edit(self) -> None:
        """Ensure the hook leaves reloads unheld for a Lua edit outside the live tree."""
        self.run_hook(self.edit_payload("/r/foo/.claude/worktrees/bar/tools/hammerspoon/dots.lua"))
        self.assertFalse(self.hold_path().exists())

    def test_skips_the_hold_for_a_non_lua_edit(self) -> None:
        """Ensure the hook leaves reloads unheld for a non-Lua edit."""
        self.run_hook(self.edit_payload("/tmp/notes.md"))
        self.assertFalse(self.hold_path().exists())

    def test_stays_silent_on_a_stop_without_a_hold(self) -> None:
        """Ensure the hook leaves Hammerspoon alone when the reply edited no live module."""
        self.assertEqual(self.run_hook({"hook_event_name": "Stop", "session_id": self.SESSION_ID}), "")


if __name__ == "__main__":
    unittest.main()
