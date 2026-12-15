#!/usr/bin/env python3
"""
Tests for run_hook_tests_for_changed_files.sh: which hook suites a changed file selects.

Each test builds a sandbox holding the runner at its real relative path and a
hooks dir of tiny fake suites, each writing a marker file when it runs, then
runs the runner from the sandbox and reads back which markers appeared.
"""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
RUNNER_NAME = "run_hook_tests_for_changed_files.sh"
HOOKS_DIR = "ai/files/Users/user/.claude/hooks"


def shell_suite(name: str) -> str:
    """
    Builds a shell test suite that records its run in the marker dir.

    :param name: Hook name the suite records (e.g. "alpha").
    :return: Script source.
    """
    return "".join(
        [
            "#!/usr/bin/env bash\n",
            f'touch "${{MARKER_DIR}}/{name}"\n',
        ]
    )


def python_suite(name: str) -> str:
    """
    Builds a Python test suite that records its run in the marker dir.

    :param name: Hook name the suite records (e.g. "beta").
    :return: Script source.
    """
    return "".join(
        [
            "import os\n",
            "import pathlib\n",
            f'pathlib.Path(os.environ["MARKER_DIR"], "{name}").touch()\n',
        ]
    )


class RunHookTestsForChangedFilesTest(unittest.TestCase):
    """Test the `run_hook_tests_for_changed_files.sh` script."""

    def setUp(self) -> None:
        """Builds a sandbox with the runner and three fake hooks."""
        self.sandbox = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.sandbox)
        (self.sandbox / "script").mkdir()
        shutil.copy(SCRIPT_DIR / RUNNER_NAME, self.sandbox / "script" / RUNNER_NAME)
        self.hooks = self.sandbox / HOOKS_DIR
        self.hooks.mkdir(parents=True)
        self.markers = self.sandbox / "markers"
        self.markers.mkdir()

        # Give alpha a shell suite with test cases, beta a Python suite that
        # imports a shared module, gamma a hook naming only a longer identifier.
        self.write_hook(name="alpha.sh", content="#!/usr/bin/env bash\n")
        self.write_hook(name="alpha_test.sh", content=shell_suite(name="alpha"))
        self.write_hook(name="alpha_test_cases.json", content="[]\n")
        self.write_hook(name="beta.py", content="import shared_util\n")
        self.write_hook(name="beta_test.py", content=python_suite(name="beta"))
        self.write_hook(name="gamma.sh", content="source shared_util_extra.sh\n")
        self.write_hook(name="gamma_test.sh", content=shell_suite(name="gamma"))
        self.write_hook(name="shared_util.py", content="")

    def write_hook(
        self,
        name: str,
        content: str,
    ) -> None:
        """
        Writes a file into the sandbox hooks dir.

        :param name: File name (e.g. "alpha.sh").
        :param content: File content.
        """
        (self.hooks / name).write_text(content)

    def run_runner(
        self,
        changed_files: list[str],
    ) -> subprocess.CompletedProcess[str]:
        """
        Runs the runner from the sandbox on the given changed files.

        :param changed_files: Paths relative to the sandbox root (e.g. "README.md").
        :return: Finished process with its output captured.
        """
        return subprocess.run(
            ["bash", f"script/{RUNNER_NAME}", *changed_files],
            capture_output=True,
            check=False,
            cwd=self.sandbox,
            env={**os.environ, "MARKER_DIR": str(self.markers)},
            text=True,
        )

    def suites_run(self) -> set[str]:
        """Returns the hook names whose suites wrote a marker."""
        return {marker.name for marker in self.markers.iterdir()}

    def test_selects_suite_for_changed_hook(self) -> None:
        """Ensure the runner runs a hook's suite when the hook itself changes."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha.sh"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha"})

    def test_selects_suite_for_changed_test_cases(self) -> None:
        """Ensure the runner runs a hook's suite when its test cases change."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha_test_cases.json"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha"})

    def test_selects_suite_for_changed_test(self) -> None:
        """Ensure the runner runs a Python suite when the test file itself changes."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/beta_test.py"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"beta"})

    def test_selects_dependents_of_changed_shared_file(self) -> None:
        """Ensure the runner runs only suites naming a shared file as a whole word when it changes."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/shared_util.py"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"beta"})

    def test_skips_file_outside_hooks_dir(self) -> None:
        """Ensure the runner runs nothing when only a file outside the hooks dir changes."""
        result = self.run_runner(changed_files=["README.md"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), set())

    def test_selects_every_suite_when_runner_changes(self) -> None:
        """Ensure the runner runs every suite when the runner itself changes."""
        result = self.run_runner(changed_files=[f"script/{RUNNER_NAME}"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha", "beta", "gamma"})

    def test_selects_every_suite_when_wrapper_changes(self) -> None:
        """Ensure the runner runs every suite when the git-env wrapper changes."""
        result = self.run_runner(changed_files=["script/run_test_without_outer_git_env.sh"])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha", "beta", "gamma"})

    def test_runs_nothing_without_changed_files(self) -> None:
        """Ensure the runner runs nothing and exits 0 when given no changed files."""
        result = self.run_runner(changed_files=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), set())

    def test_fails_and_names_failing_suite(self) -> None:
        """Ensure the runner exits 1 and names the suite when a selected suite fails."""
        self.write_hook(name="alpha_test.sh", content="#!/usr/bin/env bash\nexit 1\n")

        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha.sh", f"{HOOKS_DIR}/beta.py"])

        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("Failed suites:\n  alpha_test.sh\n", result.stdout)
        self.assertNotIn("beta_test.py\n", result.stdout.split("Failed suites:")[1])
        self.assertEqual(self.suites_run(), {"beta"})


if __name__ == "__main__":
    unittest.main()
