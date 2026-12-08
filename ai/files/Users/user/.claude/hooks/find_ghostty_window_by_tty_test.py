#!/usr/bin/env python3
"""
Tests for find_ghostty_window_by_tty: the script each lookup runs and what it makes of osascript's answer.

Stands in for osascript, so the suite never touches a live Ghostty window.
"""

import subprocess
import unittest
from unittest.mock import MagicMock
from unittest.mock import patch

from find_ghostty_window_by_tty import SET_LABEL_STATEMENT
from find_ghostty_window_by_tty import ghostty_window_for_tty
from find_ghostty_window_by_tty import label_ghostty_tab_for_tty


def completed(
    returncode: int,
    stdout: str,
) -> subprocess.CompletedProcess[str]:
    """
    Returns an osascript result as `subprocess.run` would hand it back.

    :param returncode: Exit status (e.g. 0 on success).
    :param stdout: What the script returned (e.g. "tab-group-123456789").
    :return: The completed process, with an error on stderr when it failed.
    """
    return subprocess.CompletedProcess(
        args=["osascript"],
        returncode=returncode,
        stdout=stdout,
        stderr="" if returncode == 0 else "execution error",
    )


class GhosttyWindowForTtyTest(unittest.TestCase):
    """Test the `ghostty_window_for_tty` function."""

    @patch("subprocess.run")
    def test_returns_the_window_holding_the_tty(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure ghostty_window_for_tty returns the window id osascript answers with."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="tab-group-123456789\n")
        window_id = ghostty_window_for_tty(tty="/dev/ttys003", log=MagicMock())
        self.assertEqual(window_id, "tab-group-123456789")

    @patch("subprocess.run")
    def test_leaves_the_tab_name_alone(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure ghostty_window_for_tty passes only the tty and sets no tab label."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="tab-group-123456789\n")
        ghostty_window_for_tty(tty="/dev/ttys003", log=MagicMock())
        self.assertEqual(mock_subprocess_run.call_args.args[0], ["osascript", "-", "/dev/ttys003"])
        self.assertNotIn(SET_LABEL_STATEMENT, mock_subprocess_run.call_args.kwargs["input"])

    @patch("subprocess.run")
    def test_returns_none_when_no_terminal_holds_the_tty(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure ghostty_window_for_tty returns None and logs when the script finds no terminal."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="\n")
        log = MagicMock()
        window_id = ghostty_window_for_tty(tty="/dev/ttys003", log=log)
        self.assertIsNone(window_id)
        log.assert_called_once_with("no Ghostty terminal holds /dev/ttys003")

    @patch("subprocess.run")
    def test_returns_none_when_osascript_fails(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure ghostty_window_for_tty returns None and logs when osascript exits nonzero."""
        mock_subprocess_run.return_value = completed(returncode=1, stdout="")
        log = MagicMock()
        window_id = ghostty_window_for_tty(tty="/dev/ttys003", log=log)
        self.assertIsNone(window_id)
        log.assert_called_once_with(
            "find Ghostty window for /dev/ttys003 failed (osascript exit 1): execution error",
        )


class LabelGhosttyTabForTtyTest(unittest.TestCase):
    """Test the `label_ghostty_tab_for_tty` function."""

    @patch("subprocess.run")
    def test_sets_the_label_on_the_matching_tab(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure label_ghostty_tab_for_tty passes the label as an argument and runs the label statement."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="tab-group-123456789\n")
        labeled = label_ghostty_tab_for_tty(tty="/dev/ttys003", label="claude-window-1234", log=MagicMock())
        self.assertTrue(labeled)
        self.assertEqual(
            mock_subprocess_run.call_args.args[0],
            ["osascript", "-", "/dev/ttys003", "claude-window-1234"],
        )
        self.assertIn(SET_LABEL_STATEMENT, mock_subprocess_run.call_args.kwargs["input"])

    @patch("subprocess.run")
    def test_clears_the_label_with_an_empty_name(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure label_ghostty_tab_for_tty still runs the label statement when the label is empty."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="tab-group-123456789\n")
        label_ghostty_tab_for_tty(tty="/dev/ttys003", label="", log=MagicMock())
        self.assertEqual(mock_subprocess_run.call_args.args[0], ["osascript", "-", "/dev/ttys003", ""])
        self.assertIn(SET_LABEL_STATEMENT, mock_subprocess_run.call_args.kwargs["input"])

    @patch("subprocess.run")
    def test_returns_false_when_no_terminal_holds_the_tty(
        self,
        mock_subprocess_run: MagicMock,
    ) -> None:
        """Ensure label_ghostty_tab_for_tty returns False when the script finds no terminal."""
        mock_subprocess_run.return_value = completed(returncode=0, stdout="\n")
        labeled = label_ghostty_tab_for_tty(tty="/dev/ttys003", label="claude-window-1234", log=MagicMock())
        self.assertFalse(labeled)


if __name__ == "__main__":
    unittest.main()
