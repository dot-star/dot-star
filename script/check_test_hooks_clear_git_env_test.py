#!/usr/bin/env python3
"""Tests for check_test_hooks_clear_git_env: which pre-commit hooks must start with the wrapper."""

import unittest
from typing import Any

from check_test_hooks_clear_git_env import find_test_hooks_skipping_wrapper_edits
from check_test_hooks_clear_git_env import find_unwrapped_test_hooks


def local_config(entries: dict[str, str]) -> dict[str, Any]:
    """
    Builds a pre-commit config holding one local hook per entry.

    :param entries: Hook id to entry (e.g. `{"foo-tests": "bash foo_test.sh"}`).
    :return: Config shaped the way `yaml.safe_load` returns it.
    """
    hooks = [
        {
            "id": hook_id,
            "entry": entry,
        }
        for hook_id, entry in entries.items()
    ]
    return {
        "repos": [
            {"hooks": hooks},
        ],
    }


class FindUnwrappedTestHooksTest(unittest.TestCase):
    """Test the `find_unwrapped_test_hooks` function."""

    def test_flags_shell_suite_without_wrapper(self) -> None:
        """Ensure find_unwrapped_test_hooks flags a shell suite when its entry skips the wrapper."""
        config = local_config(entries={"foo-tests": "bash tools/foo_test.sh"})

        self.assertEqual(find_unwrapped_test_hooks(config=config), ["foo-tests"])

    def test_flags_python_suite_without_wrapper(self) -> None:
        """Ensure find_unwrapped_test_hooks flags a Python suite when its entry skips the wrapper."""
        config = local_config(entries={"bar-tests": "python3 tools/bar_test.py"})

        self.assertEqual(find_unwrapped_test_hooks(config=config), ["bar-tests"])

    def test_flags_unittest_discovery_without_wrapper(self) -> None:
        """Ensure find_unwrapped_test_hooks flags unittest discovery when its entry skips the wrapper."""
        config = local_config(entries={"baz-tests": "python3 -m unittest discover --start-directory script"})

        self.assertEqual(find_unwrapped_test_hooks(config=config), ["baz-tests"])

    def test_passes_wrapped_suite(self) -> None:
        """Ensure find_unwrapped_test_hooks passes a suite when its entry starts with the wrapper."""
        config = local_config(
            entries={"foo-tests": "bash script/run_test_without_outer_git_env.sh bash tools/foo_test.sh"}
        )

        self.assertEqual(find_unwrapped_test_hooks(config=config), [])

    def test_flags_wrapper_named_later_in_entry(self) -> None:
        """Ensure find_unwrapped_test_hooks flags a suite when the wrapper runs after it instead of first."""
        config = local_config(
            entries={"foo-tests": "bash tools/foo_test.sh bash script/run_test_without_outer_git_env.sh"}
        )

        self.assertEqual(find_unwrapped_test_hooks(config=config), ["foo-tests"])

    def test_ignores_non_test_hooks(self) -> None:
        """Ensure find_unwrapped_test_hooks ignores a hook when its entry runs no test suite."""
        config = local_config(entries={"lint": "python3 script/check_foo.py --rule-set=shell"})

        self.assertEqual(find_unwrapped_test_hooks(config=config), [])

    def test_ignores_remote_hooks_without_entry(self) -> None:
        """Ensure find_unwrapped_test_hooks ignores a remote hook when it carries no entry."""
        config = {
            "repos": [
                {
                    "repo": "https://example.invalid/foo",
                    "hooks": [
                        {"id": "foo"},
                    ],
                },
            ],
        }

        self.assertEqual(find_unwrapped_test_hooks(config=config), [])


class FindTestHooksSkippingWrapperEditsTest(unittest.TestCase):
    """Test the `find_test_hooks_skipping_wrapper_edits` function."""

    def test_flags_wrapped_hook_whose_files_miss_wrapper(self) -> None:
        """Ensure find_test_hooks_skipping_wrapper_edits flags a wrapped hook when its files pattern misses the wrapper."""
        hook = {
            "id": "foo-tests",
            "entry": "bash script/run_test_without_outer_git_env.sh bash tools/foo_test.sh",
            "files": "^tools/foo",
        }
        config = {
            "repos": [
                {
                    "hooks": [hook],
                },
            ],
        }

        self.assertEqual(find_test_hooks_skipping_wrapper_edits(config=config), ["foo-tests"])

    def test_passes_wrapped_hook_whose_files_match_wrapper(self) -> None:
        """Ensure find_test_hooks_skipping_wrapper_edits passes a wrapped hook when its files pattern matches the wrapper."""
        hook = {
            "id": "foo-tests",
            "entry": "bash script/run_test_without_outer_git_env.sh bash tools/foo_test.sh",
            "files": "(?x)(\n  ^tools/foo\n  |^script/run_test_without_outer_git_env\\.sh$\n)\n",
        }
        config = {
            "repos": [
                {
                    "hooks": [hook],
                },
            ],
        }

        self.assertEqual(find_test_hooks_skipping_wrapper_edits(config=config), [])

    def test_passes_wrapped_hook_without_files(self) -> None:
        """Ensure find_test_hooks_skipping_wrapper_edits passes a wrapped hook when it has no files pattern."""
        config = local_config(
            entries={"foo-tests": "bash script/run_test_without_outer_git_env.sh bash tools/foo_test.sh"}
        )

        self.assertEqual(find_test_hooks_skipping_wrapper_edits(config=config), [])

    def test_ignores_unwrapped_hooks(self) -> None:
        """Ensure find_test_hooks_skipping_wrapper_edits ignores a hook when its entry skips the wrapper."""
        hook = {
            "id": "lint",
            "entry": "python3 script/check_foo.py",
            "files": "^script/check_foo",
        }
        config = {
            "repos": [
                {
                    "hooks": [hook],
                },
            ],
        }

        self.assertEqual(find_test_hooks_skipping_wrapper_edits(config=config), [])


if __name__ == "__main__":
    unittest.main()
