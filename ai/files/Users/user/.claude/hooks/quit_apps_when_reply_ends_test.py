#!/usr/bin/env python3
"""
Tests for quit_apps_when_reply_ends: when a finished reply quits the apps its session opened.

Runs the real hook and the real `alias_docker` against a stand-in `docker` and
`osascript`, so no test opens or quits a real app.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import uuid
from pathlib import Path

from claude_session_dir import claude_session_dir

HOOK_PATH = Path(__file__).resolve().parent / "quit_apps_when_reply_ends.py"
ALIASES_PATH = Path(__file__).resolve().parents[6] / "tools/docker/.aliases.sh"

# Tell Docker's own quit command apart from the standard macOS request, which breaks it.
DOCKER_QUIT = "Docker, by its own command"

# Answer `ps` with the containers file, and fail `stats` until Docker is "opened".
FAKE_DOCKER = """#!/usr/bin/env bash
if [[ "$1" == "ps" ]]; then
    cat "${SCRATCH_DIR}/containers"
elif [[ "$*" == "desktop stop --detach" ]]; then
    echo "Docker, by its own command" >>"${SCRATCH_DIR}/quit"
elif [[ "$1" == "stats" ]]; then
    [[ -e "${SCRATCH_DIR}/opened" ]]
fi
"""

# Log the app name, the last argument the hook passes.
FAKE_OSASCRIPT = """#!/usr/bin/env bash
echo "${@: -1}" >>"${SCRATCH_DIR}/quit"
"""

# Source the real aliases as macOS with the app installed, then run one docker command.
RUN_ALIAS = """
OSTYPE="darwin"
source "$1"
require_docker() { :; }
open() { touch "${SCRATCH_DIR}/opened"; }
alias_docker run foo
"""


class QuitAppsTest(unittest.TestCase):
    """Test the hook end to end, from an app being recorded to the reply ending."""

    def setUp(self) -> None:
        """Create the stand-in commands and a home folder holding the hooks."""
        self.scratch = Path(tempfile.mkdtemp())
        self.session_id = uuid.uuid4().hex
        self.transcript = self.scratch / "transcript.jsonl"
        self.transcript.touch()
        (self.scratch / "containers").touch()

        bin_dir = self.scratch / "bin"
        bin_dir.mkdir()
        for name, script in (("docker", FAKE_DOCKER), ("osascript", FAKE_OSASCRIPT)):
            (bin_dir / name).write_text(script)
            (bin_dir / name).chmod(0o755)

        (self.scratch / ".claude").mkdir()
        (self.scratch / ".claude/hooks").symlink_to(HOOK_PATH.parent)

        self.env = dict(os.environ)
        self.env["CLAUDE_CODE_SESSION_ID"] = self.session_id
        self.env["SCRATCH_DIR"] = str(self.scratch)
        self.env["HOME"] = str(self.scratch)
        self.env["PATH"] = f"{bin_dir}:{os.environ['PATH']}"

    def tearDown(self) -> None:
        """Remove the scratch folder and the session's tmp dir."""
        shutil.rmtree(self.scratch)
        session_dir = claude_session_dir(self.session_id)
        if session_dir is not None:
            shutil.rmtree(session_dir, ignore_errors=True)

    def run_docker_command(self) -> None:
        """Run a docker command through the real `alias_docker`."""
        subprocess.run(
            [
                "bash",
                "-c",
                RUN_ALIAS,
                "_",
                str(ALIASES_PATH),
            ],
            env=self.env,
            capture_output=True,
            check=True,
        )

    def record_app(
        self,
        app_name: str,
    ) -> None:
        """
        Record an app the way a wrapper that opens it does.

        :param app_name: App name to record.
        """
        subprocess.run(
            [
                sys.executable,
                str(HOOK_PATH),
                "--record",
                app_name,
            ],
            env=self.env,
            check=True,
        )

    def end_reply(self) -> list[str]:
        """
        Run the hook the way a finished reply does.

        :return: Every app told to quit so far, in order.
        """
        return self.run_hook("Stop")

    def run_hook(
        self,
        event: str,
    ) -> list[str]:
        """
        Run the hook for one event.

        :param event: Hook event name (e.g. "Stop", "SessionEnd").
        :return: Every app told to quit so far, in order.
        """
        payload = {
            "hook_event_name": event,
            "session_id": self.session_id,
            "transcript_path": str(self.transcript),
        }
        subprocess.run(
            [
                sys.executable,
                str(HOOK_PATH),
            ],
            input=json.dumps(payload),
            env=self.env,
            text=True,
            check=True,
        )

        quit_log = self.scratch / "quit"
        if not quit_log.exists():
            return []

        return quit_log.read_text().splitlines()

    def test_quits_an_app_without_a_check(self) -> None:
        """Ensure the hook quits a recorded app that has no in-use check."""
        self.record_app("Foo Bar")
        self.assertEqual(self.end_reply(), ["Foo Bar"])

    def test_quits_an_idle_app_beside_a_busy_one(self) -> None:
        """Ensure the hook quits the idle app now and the busy one once it's free."""
        self.record_app("Docker")
        self.record_app("Foo Bar")
        (self.scratch / "containers").write_text("1234567890ab\n")
        self.assertEqual(self.end_reply(), ["Foo Bar"])
        (self.scratch / "containers").write_text("")
        self.assertEqual(self.end_reply(), ["Foo Bar", DOCKER_QUIT])

    def test_quits_docker_the_session_opened(self) -> None:
        """Ensure the hook quits Docker once when this session's command opened it."""
        self.run_docker_command()
        self.assertEqual(self.end_reply(), [DOCKER_QUIT])
        self.assertEqual(self.end_reply(), [DOCKER_QUIT])

    def test_leaves_docker_that_was_already_open(self) -> None:
        """Ensure the hook leaves Docker open when it was running before the command."""
        (self.scratch / "opened").touch()
        self.run_docker_command()
        self.assertEqual(self.end_reply(), [])

    def test_waits_for_a_running_container(self) -> None:
        """Ensure the hook holds off while a container runs, then quits once it's gone."""
        self.run_docker_command()
        (self.scratch / "containers").write_text("1234567890ab\n")
        self.assertEqual(self.end_reply(), [])
        (self.scratch / "containers").write_text("")
        self.assertEqual(self.end_reply(), [DOCKER_QUIT])

    def test_waits_for_a_background_command(self) -> None:
        """Ensure the hook holds off for a background command, until the session itself ends."""
        self.run_docker_command()
        tool_use = {
            "type": "tool_use",
            "id": "toolu_1234567",
            "name": "Bash",
            "input": {"command": "docker run foo"},
        }
        tool_result = {
            "type": "tool_result",
            "tool_use_id": "toolu_1234567",
            "content": "Command running in background with ID: abc1234",
        }
        entries = [
            {
                "type": "assistant",
                "message": {"content": [tool_use]},
            },
            {
                "type": "user",
                "message": {"content": [tool_result]},
            },
        ]
        with self.transcript.open("w") as transcript:
            for entry in entries:
                transcript.write(json.dumps(entry) + "\n")

        self.assertEqual(self.end_reply(), [])
        self.assertEqual(self.run_hook("SessionEnd"), [DOCKER_QUIT])


if __name__ == "__main__":
    unittest.main()
