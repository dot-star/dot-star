#!/usr/bin/env python3
"""
Tests for quit_docker_when_reply_ends: when a finished reply quits Docker Desktop.

Runs the real hook and the real `alias_docker` against a stand-in `docker` that
logs its arguments, so no test touches Docker Desktop.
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

HOOK_PATH = Path(__file__).resolve().parent / "quit_docker_when_reply_ends.py"
ALIASES_PATH = Path(__file__).resolve().parents[6] / "tools/docker/.aliases.sh"

QUIT_CALL = "desktop stop --detach"

# Answer `ps` with the containers file, and fail `stats` until Docker is "opened".
FAKE_DOCKER = """#!/usr/bin/env bash
echo "$*" >>"${FAKE_DOCKER_DIR}/calls"
if [[ "$1" == "ps" ]]; then
    cat "${FAKE_DOCKER_DIR}/containers"
elif [[ "$1" == "stats" ]]; then
    [[ -e "${FAKE_DOCKER_DIR}/opened" ]]
fi
"""

# Source the real aliases as macOS with the app installed, then run one docker command.
RUN_ALIAS = """
OSTYPE="darwin"
source "$1"
require_docker() { :; }
open() { touch "${FAKE_DOCKER_DIR}/opened"; }
alias_docker run foo
"""


class QuitDockerTest(unittest.TestCase):
    """Test the hook end to end, from `alias_docker` opening Docker to the reply ending."""

    def setUp(self) -> None:
        """Create the stand-in docker and a home folder holding the hooks."""
        self.scratch = Path(tempfile.mkdtemp())
        self.session_id = uuid.uuid4().hex
        self.transcript = self.scratch / "transcript.jsonl"
        self.transcript.touch()
        (self.scratch / "containers").touch()

        docker = self.scratch / "bin/docker"
        docker.parent.mkdir()
        docker.write_text(FAKE_DOCKER)
        docker.chmod(0o755)

        (self.scratch / ".claude").mkdir()
        (self.scratch / ".claude/hooks").symlink_to(HOOK_PATH.parent)

        self.env = dict(os.environ)
        self.env["CLAUDE_CODE_SESSION_ID"] = self.session_id
        self.env["FAKE_DOCKER_DIR"] = str(self.scratch)
        self.env["HOME"] = str(self.scratch)
        self.env["PATH"] = f"{docker.parent}:{os.environ['PATH']}"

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

    def end_reply(self) -> int:
        """
        Run the hook the way a finished reply does.

        :return: How many times Docker has been told to quit so far.
        """
        payload = {
            "hook_event_name": "Stop",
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

        calls = self.scratch / "calls"
        if not calls.exists():
            return 0

        return calls.read_text().splitlines().count(QUIT_CALL)

    def test_quits_docker_the_session_opened(self) -> None:
        """Ensure the hook quits Docker once when this session's command opened it."""
        self.run_docker_command()
        self.assertEqual(self.end_reply(), 1)
        self.assertEqual(self.end_reply(), 1)

    def test_leaves_docker_that_was_already_open(self) -> None:
        """Ensure the hook leaves Docker open when it was running before the command."""
        (self.scratch / "opened").touch()
        self.run_docker_command()
        self.assertEqual(self.end_reply(), 0)

    def test_waits_for_a_running_container(self) -> None:
        """Ensure the hook holds off while a container runs, then quits once it's gone."""
        self.run_docker_command()
        (self.scratch / "containers").write_text("1234567890ab\n")
        self.assertEqual(self.end_reply(), 0)
        (self.scratch / "containers").write_text("")
        self.assertEqual(self.end_reply(), 1)

    def test_waits_for_a_background_command(self) -> None:
        """Ensure the hook holds off while one of the session's background commands runs."""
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

        self.assertEqual(self.end_reply(), 0)


if __name__ == "__main__":
    unittest.main()
