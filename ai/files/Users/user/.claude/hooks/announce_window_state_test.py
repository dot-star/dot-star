#!/usr/bin/env python3
"""
Tests for announce_window_state: which Notification events get announced and the parent record a fork files.

Stands in for the announcement itself (`on_waiting`) and the state records it
writes, so the suite never bounces the Dock or posts a notification.
"""

import io
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

import announce_window_state
import announce_window_state_models
import announce_window_state_records

SESSION_ID = "12345678-90ab-cdef-1234-567890abcdef"
PARENT_SESSION_ID = "abcdef12-3456-7890-abcd-ef1234567890"
AGENT_ID = "a1234567890abcdef"
SIBLING_AGENT_ID = "abcdef1234567890a"
TOOL_USE_ID = "toolu_0123456789abcdef"


class NotificationTest(unittest.TestCase):
    """Test the Notification branch of `main`."""

    def setUp(self) -> None:
        for patcher in [
            mock.patch.object(announce_window_state, "objective", return_value=""),
            mock.patch.object(announce_window_state, "log"),
            mock.patch.object(announce_window_state, "record_notification_state"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

        on_waiting = mock.patch.object(announce_window_state, "on_waiting")
        self.on_waiting = on_waiting.start()
        self.addCleanup(on_waiting.stop)

    def notify(
        self,
        event: dict[str, Any],
    ) -> None:
        """
        Runs the hook on a Notification event.

        :param event: Notification payload minus the session id, as loose as the JSON Claude Code sends (e.g. `{"notification_type": "idle_prompt"}`).
        """
        payload = json.dumps({"session_id": SESSION_ID, **event})
        with (
            mock.patch.object(sys, "argv", ["announce_window_state.py", "Notification"]),
            mock.patch.object(sys, "stdin", io.StringIO(payload)),
        ):
            announce_window_state.main()

    def test_announces_a_permission_prompt(self) -> None:
        """Ensure main announces a notification when it asks the user for a decision."""
        self.notify({"notification_type": "permission_prompt"})
        self.on_waiting.assert_called_once()

    def test_stays_silent_on_auth_success(self) -> None:
        """Ensure main skips the announcement when the notification leaves the user nothing to do."""
        self.notify({"notification_type": "auth_success"})
        self.on_waiting.assert_not_called()

    def test_stays_silent_without_a_notification_type(self) -> None:
        """Ensure main skips the announcement when the notification carries no type."""
        self.notify({"message": "Something happened"})
        self.on_waiting.assert_not_called()


class EventIdentityTest(unittest.TestCase):
    """Test the `event_identity` function."""

    def test_names_the_subagent_inside_the_session(self) -> None:
        """Ensure event_identity logs the agent id beside the session id when a subagent fires the event."""
        line = announce_window_state.event_identity(
            event_name="PostToolUse",
            event={
                "agent_id": AGENT_ID,
                "agent_type": "fork",
                "session_id": SESSION_ID,
                "tool_name": "Bash",
                "tool_use_id": TOOL_USE_ID,
            },
        )
        self.assertEqual(
            line,
            f"event PostToolUse: session_id={SESSION_ID} agent_id={AGENT_ID} agent_type=fork tool_name=Bash tool_use_id={TOOL_USE_ID} notification_type=-",
        )

    def test_dashes_the_fields_the_main_thread_lacks(self) -> None:
        """Ensure event_identity logs a dash for each field when the main thread's event carries none of them."""
        line = announce_window_state.event_identity(
            event_name="Stop",
            event={"session_id": SESSION_ID},
        )
        self.assertEqual(
            line,
            f"event Stop: session_id={SESSION_ID} agent_id=- agent_type=- tool_name=- tool_use_id=- notification_type=-",
        )


class ForkParentTest(unittest.TestCase):
    """Test the parent record `main` files for a forked session."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        self.state_dir = Path(state_dir.name)

        for patcher in [
            mock.patch.object(announce_window_state_models, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state_records, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state, "objective", return_value=""),
            mock.patch.object(announce_window_state, "log"),
            mock.patch.object(announce_window_state, "set_title"),
            mock.patch.object(announce_window_state, "capture_window_id"),
            mock.patch.object(announce_window_state_records, "withdraw_notification"),
            mock.patch.object(announce_window_state_records, "flag_attention"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def run_hook(
        self,
        event_name: str,
        forked_from: str | None,
    ) -> None:
        """
        Runs the hook on an event for `SESSION_ID`.

        :param event_name: Hook event name (e.g. "SessionStart").
        :param forked_from: Parent session id to set as `CLAUDE_FORKED_FROM`, or None to leave it unset.
        """
        environment = {key: value for key, value in os.environ.items() if key != "CLAUDE_FORKED_FROM"}
        if forked_from is not None:
            environment["CLAUDE_FORKED_FROM"] = forked_from
        payload = json.dumps({"session_id": SESSION_ID, "source": "startup"})
        with (
            mock.patch.object(sys, "argv", ["announce_window_state.py", event_name]),
            mock.patch.object(sys, "stdin", io.StringIO(payload)),
            mock.patch.dict(os.environ, environment, clear=True),
        ):
            announce_window_state.main()

    def test_records_the_parent_of_a_fork(self) -> None:
        """Ensure main records the parent session id when the session was forked."""
        self.run_hook(event_name="SessionStart", forked_from=PARENT_SESSION_ID)
        self.assertEqual((self.state_dir / f"{SESSION_ID}.parent").read_text(), PARENT_SESSION_ID)

    def test_skips_the_parent_record_without_a_fork(self) -> None:
        """Ensure main records no parent when the session wasn't forked."""
        self.run_hook(event_name="SessionStart", forked_from=None)
        self.assertFalse((self.state_dir / f"{SESSION_ID}.parent").exists())

    def test_deletes_the_parent_record_at_session_end(self) -> None:
        """Ensure main deletes the parent record when the forked session ends."""
        self.run_hook(event_name="SessionStart", forked_from=PARENT_SESSION_ID)
        self.run_hook(event_name="SessionEnd", forked_from=PARENT_SESSION_ID)
        self.assertFalse((self.state_dir / f"{SESSION_ID}.parent").exists())


class AgentPromptTest(unittest.TestCase):
    """Test the state word `main` records while agents in one session raise and answer prompts."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        self.state_dir = Path(state_dir.name)

        for patcher in [
            mock.patch.object(announce_window_state_models, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state_records, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state, "objective", return_value=""),
            mock.patch.object(announce_window_state, "log"),
            mock.patch.object(announce_window_state, "set_title"),
            mock.patch.object(announce_window_state, "capture_window_id"),
            mock.patch.object(announce_window_state, "on_waiting"),
            mock.patch.object(announce_window_state_records, "withdraw_notification"),
            mock.patch.object(announce_window_state_records, "flag_attention"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

        self.run_hook(event_name="SessionStart", event={"source": "startup"})
        self.run_hook(event_name="UserPromptSubmit", event={})

    def run_hook(
        self,
        event_name: str,
        event: dict[str, Any],
    ) -> None:
        """
        Runs the hook on an event for `SESSION_ID`.

        :param event_name: Hook event name (e.g. "PermissionRequest").
        :param event: Payload minus the session id (e.g. `{"agent_id": AGENT_ID, "tool_name": "Bash"}`).
        """
        payload = json.dumps({"session_id": SESSION_ID, **event})
        with (
            mock.patch.object(sys, "argv", ["announce_window_state.py", event_name]),
            mock.patch.object(sys, "stdin", io.StringIO(payload)),
        ):
            announce_window_state.main()

    def state(self) -> str:
        """
        Returns the state word Hammerspoon's page dots would read.

        :return: The word in the session's state file (e.g. "decision").
        """
        return (self.state_dir / f"{SESSION_ID}.state").read_text()

    def test_keeps_a_fork_prompt_open_when_a_sibling_fork_finishes_a_tool(self) -> None:
        """Ensure main keeps the decision when another fork finishes the same tool the waiting fork asked about."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="PostToolUse", event={"agent_id": SIBLING_AGENT_ID, "tool_name": "Bash"})
        self.assertEqual(self.state(), "decision")

    def test_keeps_a_fork_prompt_open_when_the_main_turn_ends(self) -> None:
        """Ensure main keeps the decision when the main thread stops while a fork's prompt is open."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="Stop", event={"last_assistant_message": "Forks still running."})
        self.assertEqual(self.state(), "decision")

    def test_shows_ready_once_the_fork_prompt_closes_after_the_main_turn_ended(self) -> None:
        """Ensure main falls back to the ended turn's ready when the fork's prompt closes after the main thread stopped."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="Stop", event={"last_assistant_message": "Forks still running."})
        self.run_hook(event_name="PermissionDenied", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.assertEqual(self.state(), "ready")

    def test_closes_a_fork_prompt_on_its_own_tool_result(self) -> None:
        """Ensure main records busy when the waiting fork's own tool finishes."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="PostToolUse", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.assertEqual(self.state(), "busy")

    def test_closes_a_fork_prompt_when_the_fork_stops(self) -> None:
        """Ensure main ends the decision when the fork that raised it stops."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="SubagentStop", event={"agent_id": AGENT_ID})
        self.assertEqual(self.state(), "busy")

    def test_skips_a_second_prompt_for_the_notification_of_an_open_one(self) -> None:
        """Ensure main ends the decision on the fork's answer when the permission notification carried no agent id."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="Notification", event={"notification_type": "permission_prompt"})
        self.run_hook(event_name="PostToolUse", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.assertEqual(self.state(), "busy")

    def test_keeps_a_main_prompt_open_when_a_sibling_tool_finishes(self) -> None:
        """Ensure main keeps the decision when a parallel tool on the main thread finishes while a question waits."""
        self.run_hook(event_name="PreToolUse", event={"tool_name": "AskUserQuestion"})
        self.run_hook(event_name="PostToolUse", event={"tool_name": "Read"})
        self.assertEqual(self.state(), "decision")

    def test_closes_every_prompt_on_a_new_user_prompt(self) -> None:
        """Ensure main records busy when the user submits a prompt while a stale prompt is on file."""
        self.run_hook(event_name="PermissionRequest", event={"agent_id": AGENT_ID, "tool_name": "Bash"})
        self.run_hook(event_name="UserPromptSubmit", event={})
        self.assertEqual(self.state(), "busy")


class WindowRecordTest(unittest.TestCase):
    """Test the window record `main` rewrites when the user submits a prompt."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        self.state_dir = Path(state_dir.name)
        self.capture_window_id = mock.Mock()
        self.records_log = mock.Mock()

        for patcher in [
            mock.patch.object(announce_window_state_models, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state_records, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state, "log"),
            mock.patch.object(announce_window_state, "capture_window_id", self.capture_window_id),
            mock.patch.object(announce_window_state_records, "log", self.records_log),
            mock.patch.object(announce_window_state_records, "withdraw_notification"),
            mock.patch.object(announce_window_state_records, "flag_attention"),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def run_hook(
        self,
        event_name: str,
    ) -> None:
        """
        Runs the hook on an event for `SESSION_ID`.

        :param event_name: Hook event name (e.g. "UserPromptSubmit").
        """
        payload = json.dumps({"session_id": SESSION_ID})
        with (
            mock.patch.object(sys, "argv", ["announce_window_state.py", event_name]),
            mock.patch.object(sys, "stdin", io.StringIO(payload)),
        ):
            announce_window_state.main()

    def submit_prompt(self) -> None:
        """Runs the hook on a UserPromptSubmit event for `SESSION_ID`."""
        self.run_hook(event_name="UserPromptSubmit")

    def test_recaptures_a_missing_window_record(self) -> None:
        """Ensure main captures the window again when the session's window record is gone."""
        self.submit_prompt()
        self.capture_window_id.assert_called_once()

    def test_keeps_a_window_record_on_file(self) -> None:
        """Ensure main leaves the window record alone when one is already on file."""
        (self.state_dir / f"{SESSION_ID}.window").write_text("1234 com.example.terminal")
        self.submit_prompt()
        self.capture_window_id.assert_not_called()

    def test_sets_the_window_record_aside_at_session_end(self) -> None:
        """Ensure main moves the window record to its closed name when the session ends, for the cleanup after claude exits."""
        window_record = self.state_dir / f"{SESSION_ID}.window"
        window_record.write_text("1234 com.example.terminal")
        self.run_hook(event_name="SessionEnd")
        self.assertFalse(window_record.exists())
        closed_window_record = self.state_dir / f"{SESSION_ID}.closed_window"
        self.assertEqual(closed_window_record.read_text(), "1234 com.example.terminal")
        self.records_log.assert_called_once_with(f"set aside window record for session {SESSION_ID}")

    def test_stays_silent_at_session_end_without_a_window_record(self) -> None:
        """Ensure main logs no removal when the session ends with no window record on file."""
        self.run_hook(event_name="SessionEnd")
        self.records_log.assert_not_called()


class ForgetRecordsFromBeforeBootTest(unittest.TestCase):
    """Test the `forget_records_from_before_boot` function."""

    def setUp(self) -> None:
        state_dir = tempfile.TemporaryDirectory()
        self.addCleanup(state_dir.cleanup)
        self.state_dir = Path(state_dir.name)

        # Create the old records, then take the boot moment between them and the new ones.
        self.old_record = self.state_dir / f"{SESSION_ID}.window"
        self.old_record.write_text("12345 com.mitchellh.ghostty")
        self.old_waiting_dir = self.state_dir / f"{SESSION_ID}.waiting"
        self.old_waiting_dir.mkdir()
        (self.old_waiting_dir / "main").write_text("")
        time.sleep(0.01)
        booted_at = time.time()
        time.sleep(0.01)
        self.new_record = self.state_dir / f"{PARENT_SESSION_ID}.window"
        self.new_record.write_text("67890 com.mitchellh.ghostty")

        for patcher in [
            mock.patch.object(announce_window_state_records, "STATE_DIR", self.state_dir),
            mock.patch.object(announce_window_state_records, "boot_time", return_value=booted_at),
        ]:
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_deletes_records_created_before_boot(self) -> None:
        """Ensure forget_records_from_before_boot deletes a record and a folder created before boot."""
        announce_window_state_records.forget_records_from_before_boot()

        self.assertFalse(self.old_record.exists())
        self.assertFalse(self.old_waiting_dir.exists())

    def test_keeps_records_created_since_boot(self) -> None:
        """Ensure forget_records_from_before_boot keeps a record created since boot."""
        announce_window_state_records.forget_records_from_before_boot()

        self.assertEqual(self.new_record.read_text(), "67890 com.mitchellh.ghostty")


if __name__ == "__main__":
    unittest.main()
