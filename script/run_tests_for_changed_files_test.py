#!/usr/bin/env python3
"""
Tests for run_tests_for_changed_files.sh: which suites a changed file selects.

Each test builds a git sandbox holding the runner at its real relative path and
tiny fake suites, each writing a marker file when it runs, then runs the runner
from the sandbox and reads back which markers appeared.
"""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
RUNNER_NAME = "run_tests_for_changed_files.sh"
WRAPPER_NAME = "run_test_like_ci.sh"
HOOKS_DIR = "ai/files/Users/user/.claude/hooks"
TOOLS_DIR = "tools/version_control"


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


class RunTestsForChangedFilesTest(unittest.TestCase):
    """Test the `run_tests_for_changed_files.sh` script."""

    def setUp(self) -> None:
        """Builds a git sandbox with the runner, three fake hooks and two fake tools."""
        self.sandbox = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.sandbox)
        subprocess.run(
            ["git", "init", "--quiet", str(self.sandbox)],
            check=True,
        )
        (self.sandbox / "script").mkdir()
        shutil.copy(SCRIPT_DIR / RUNNER_NAME, self.sandbox / "script" / RUNNER_NAME)
        shutil.copy(SCRIPT_DIR / WRAPPER_NAME, self.sandbox / "script" / WRAPPER_NAME)
        self.hooks = self.sandbox / HOOKS_DIR
        self.hooks.mkdir(parents=True)
        self.tools = self.sandbox / TOOLS_DIR
        self.tools.mkdir(parents=True)
        self.markers = self.sandbox / "markers"
        self.markers.mkdir()
        (self.sandbox / ".gitignore").write_text("markers/\n")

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

        # Give a dot-named subject a suite that sources it, and a Python tool
        # a suite that imports the hooks' shared module from another folder.
        (self.tools / ".aliases.sh").write_text("#!/usr/bin/env bash\n")
        (self.tools / ".aliases_diff_test.sh").write_text(
            "source .aliases.sh\n" + shell_suite(name="aliases_diff"),
        )
        (self.tools / "render_test.py").write_text(
            "# Renders with shared_util.\n" + python_suite(name="render"),
        )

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
        flags: list[str],
    ) -> subprocess.CompletedProcess[str]:
        """
        Runs the runner from the sandbox on the given changed files.

        :param changed_files: Paths relative to the sandbox root (e.g. "README.md").
        :param flags: Runner flags placed before the files (e.g. ["--list"]).
        :return: Finished process with its output captured.
        """
        return subprocess.run(
            ["bash", f"script/{RUNNER_NAME}", *flags, *changed_files],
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
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha.sh"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha"})

    def test_selects_suite_for_changed_test_cases(self) -> None:
        """Ensure the runner runs a hook's suite when its test cases change."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha_test_cases.json"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha"})

    def test_selects_suite_for_changed_test(self) -> None:
        """Ensure the runner runs a Python suite when the test file itself changes."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/beta_test.py"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"beta"})

    def test_selects_dependents_of_changed_shared_file(self) -> None:
        """Ensure the runner runs only suites naming a shared module as a whole word, in any folder."""
        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/shared_util.py"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"beta", "render"})

    def test_selects_suite_sourcing_dot_named_file(self) -> None:
        """Ensure the runner runs a suite that names a changed dot-named file it sources."""
        result = self.run_runner(changed_files=[f"{TOOLS_DIR}/.aliases.sh"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"aliases_diff"})

    def test_lists_selected_suites_without_running_them(self) -> None:
        """Ensure --list prints each selected suite's path and runs none of them."""
        result = self.run_runner(
            changed_files=[f"{HOOKS_DIR}/alpha.sh"],
            flags=["--list"],
        )

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout, f"{HOOKS_DIR}/alpha_test.sh\n")
        self.assertEqual(self.suites_run(), set())

    def test_skips_file_no_suite_names(self) -> None:
        """Ensure the runner runs nothing when only a file no suite names changes."""
        result = self.run_runner(changed_files=["README.md"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), set())

    def test_selects_every_suite_when_runner_changes(self) -> None:
        """Ensure the runner runs every suite when the runner itself changes."""
        result = self.run_runner(changed_files=[f"script/{RUNNER_NAME}"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha", "aliases_diff", "beta", "gamma", "render"})

    def test_selects_every_suite_when_wrapper_changes(self) -> None:
        """Ensure the runner runs every suite when the test wrapper changes."""
        result = self.run_runner(changed_files=["script/run_test_like_ci.sh"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha", "aliases_diff", "beta", "gamma", "render"})

    def test_runs_nothing_without_changed_files(self) -> None:
        """Ensure the runner runs nothing and exits 0 when given no changed files."""
        result = self.run_runner(changed_files=[], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), set())

    def test_prints_each_suite_output_whole_in_suite_order(self) -> None:
        """Ensure the runner prints each suite's output unbroken, in suite order, when a slow suite runs first."""
        self.write_hook(
            name="alpha_test.sh",
            content="#!/usr/bin/env bash\necho 'alpha start'\nsleep 0.5\necho 'alpha end'\n",
        )
        self.write_hook(name="gamma_test.sh", content="#!/usr/bin/env bash\necho 'gamma done'\n")

        result = self.run_runner(changed_files=[f"script/{RUNNER_NAME}"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        alpha_report = f"== {HOOKS_DIR}/alpha_test.sh ==\nalpha start\nalpha end\n"
        gamma_report = f"== {HOOKS_DIR}/gamma_test.sh ==\ngamma done\n"
        self.assertIn(alpha_report, result.stdout)
        self.assertIn(gamma_report, result.stdout)
        self.assertLess(result.stdout.index(alpha_report), result.stdout.index(gamma_report))

    def test_runs_suite_with_sigint_live(self) -> None:
        """Ensure the runner starts a suite with SIGINT live, so a suite can test Ctrl+C handling."""
        self.write_hook(
            name="alpha_test.sh",
            content=(
                "#!/usr/bin/env bash\n"
                "bash -c 'kill -INT $$'\n"
                "if [[ $? -eq 130 ]]; then\n"
                '    touch "${MARKER_DIR}/alpha"\n'
                "fi\n"
            ),
        )

        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha.sh"], flags=[])

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.suites_run(), {"alpha"})

    def test_fails_and_names_failing_suite(self) -> None:
        """Ensure the runner exits 1 and names the suite when a selected suite fails."""
        self.write_hook(name="alpha_test.sh", content="#!/usr/bin/env bash\nexit 1\n")

        result = self.run_runner(changed_files=[f"{HOOKS_DIR}/alpha.sh", f"{HOOKS_DIR}/beta.py"], flags=[])

        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(f"Failed suites:\n  {HOOKS_DIR}/alpha_test.sh\n", result.stdout)
        self.assertNotIn("beta_test.py\n", result.stdout.split("Failed suites:")[1])
        self.assertEqual(self.suites_run(), {"beta"})


if __name__ == "__main__":
    unittest.main()
