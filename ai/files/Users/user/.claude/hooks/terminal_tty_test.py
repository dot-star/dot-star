#!/usr/bin/env python3
"""
Tests for terminal_tty: which tty a hook finds for its claude session.

Stands in for `ps` with a fake process table, so the suite never depends on the
processes running around it.
"""

import subprocess
import unittest
from collections.abc import Callable
from unittest.mock import MagicMock
from unittest.mock import patch

import terminal_tty
from terminal_tty import controlling_tty


def fake_ps(process_table: dict[int, tuple[int, str, str]]) -> Callable[..., subprocess.CompletedProcess[str]]:
    """
    Returns a `subprocess.run` stand-in answering `ps -o <fields> -p <pid>` from the table.

    :param process_table: Process id mapped to its parent id, command and tty
        (e.g. `{200: (100, "/usr/local/bin/claude", "s007")}`); an id missing
        from the table answers like a process that has exited.
    """

    def run(
        args: list[str],
        **options: bool,
    ) -> subprocess.CompletedProcess[str]:
        if options != {"capture_output": True, "text": True, "check": False}:
            raise AssertionError(f"ps run with unexpected options {options}")

        fields = args[2]
        process_id = int(args[4])

        if process_id not in process_table:
            return subprocess.CompletedProcess(args=args, returncode=1, stdout="")

        parent_id, command, tty = process_table[process_id]

        if fields == "tty=":
            return subprocess.CompletedProcess(args=args, returncode=0, stdout=f"{tty}\n")

        return subprocess.CompletedProcess(args=args, returncode=0, stdout=f"{parent_id:>5} {command}\n")

    return run


class ControllingTtyTest(unittest.TestCase):
    """Test the `controlling_tty` function."""

    @patch.object(terminal_tty.os, "getppid")
    @patch.object(terminal_tty.subprocess, "run")
    def test_returns_claude_tty_past_a_launcher_without_one(
        self,
        mock_run: MagicMock,
        mock_getppid: MagicMock,
    ) -> None:
        """Ensure controlling_tty returns claude's tty when the hook's parent has no terminal."""
        mock_getppid.return_value = 300
        mock_run.side_effect = fake_ps(
            process_table={
                300: (200, "/bin/sh", "??"),
                200: (100, "/usr/local/bin/claude", "s007"),
                100: (1, "/bin/zsh", "s007"),
            },
        )
        self.assertEqual(controlling_tty(), "/dev/ttys007")

    @patch.object(terminal_tty.os, "getppid")
    @patch.object(terminal_tty.subprocess, "run")
    def test_returns_none_when_claude_has_no_terminal(
        self,
        mock_run: MagicMock,
        mock_getppid: MagicMock,
    ) -> None:
        """Ensure controlling_tty returns None when claude runs detached from any terminal."""
        mock_getppid.return_value = 200
        mock_run.side_effect = fake_ps(
            process_table={
                200: (1, "claude", "??"),
            },
        )
        self.assertIsNone(controlling_tty())

    @patch.object(terminal_tty.os, "getppid")
    @patch.object(terminal_tty.subprocess, "run")
    def test_returns_none_when_no_ancestor_is_claude(
        self,
        mock_run: MagicMock,
        mock_getppid: MagicMock,
    ) -> None:
        """Ensure controlling_tty returns None when the walk reaches launchd without finding claude."""
        mock_getppid.return_value = 300
        mock_run.side_effect = fake_ps(
            process_table={
                300: (100, "/bin/sh", "s004"),
                100: (1, "/bin/zsh", "s004"),
            },
        )
        self.assertIsNone(controlling_tty())

    @patch.object(terminal_tty.os, "getppid")
    @patch.object(terminal_tty.subprocess, "run")
    def test_returns_none_when_an_ancestor_has_exited(
        self,
        mock_run: MagicMock,
        mock_getppid: MagicMock,
    ) -> None:
        """Ensure controlling_tty returns None when a process in the chain is gone."""
        mock_getppid.return_value = 300
        mock_run.side_effect = fake_ps(
            process_table={},
        )
        self.assertIsNone(controlling_tty())


if __name__ == "__main__":
    unittest.main()
