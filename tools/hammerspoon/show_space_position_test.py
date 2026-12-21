#!/usr/bin/env python3
"""
Tests that keep the session dots' demo and benchmark drawing through show_space_position.lua.

The demo (`show_space_position_demo.lua`) and the benchmark
(`show_space_position_benchmark.lua`, run by `show_space_position_benchmark.sh`)
are only worth trusting while they draw exactly what the live dots draw, so
each one must reach the dots through the live module's sample row functions
and never through a copy. Drawing needs a running Hammerspoon, so these tests
read the sources rather than run them.
"""

import re
import unittest
from pathlib import Path

HAMMERSPOON_DIR = Path(__file__).resolve().parent
LIVE_PATH = HAMMERSPOON_DIR / "show_space_position.lua"
DEMO_PATH = HAMMERSPOON_DIR / "show_space_position_demo.lua"
BENCHMARK_PATH = HAMMERSPOON_DIR / "show_space_position_benchmark.lua"
BENCHMARK_RUNNER_PATH = HAMMERSPOON_DIR / "show_space_position_benchmark.sh"

# Leave the demo panel's own backdrop and labels drawable; every other element type the live module draws belongs to the dots.
PANEL_ELEMENT_TYPES = {
    "rectangle",
    "text",
}


def read(path: Path) -> str:
    """
    Returns a source file's text.

    :param path: File to read (e.g. `DEMO_PATH`).
    :return: The file's contents.
    """
    return path.read_text(encoding="utf-8")


def element_types(source: str) -> set[str]:
    """
    Returns every canvas element type a Lua source draws.

    :param source: Lua source to scan.
    :return: Element type names (e.g. "circle", "arc").
    """
    types: set[str] = set()
    for match in re.finditer(r"\btype = '(\w+)'", source):
        types.add(match.group(1))
    return types


def constant_names(source: str) -> set[str]:
    """
    Returns every upper-case name a Lua source assigns, as a top-level local or a table field.

    :param source: Lua source to scan.
    :return: Constant names (e.g. "DOT_SIZE", "RING_WIDTH").
    """
    names: set[str] = set()
    for match in re.finditer(r"^local ([A-Z][A-Z0-9_]*) =", source, flags=re.MULTILINE):
        names.add(match.group(1))
    for match in re.finditer(r"\b[A-Z][A-Z0-9_]*\.([A-Z][A-Z0-9_]*) =", source):
        names.add(match.group(1))
    for match in re.finditer(r"^\s+([A-Z][A-Z0-9_]*) = ", source, flags=re.MULTILINE):
        names.add(match.group(1))
    return names


def defined_members(
    source: str,
    table: str,
) -> set[str]:
    """
    Returns every member a Lua source defines on a global table.

    :param source: Lua source to scan.
    :param table: Global table name (e.g. "showSpacePosition").
    :return: Member names defined as a function or assigned a value.
    """
    members: set[str] = set()
    for match in re.finditer(rf"^function {table}\.(\w+)\(", source, flags=re.MULTILINE):
        members.add(match.group(1))
    for match in re.finditer(rf"^{table}\.(\w+) =", source, flags=re.MULTILINE):
        members.add(match.group(1))
    return members


def used_members(
    source: str,
    prefix: str,
) -> set[str]:
    """
    Returns every member a source reaches through a prefix.

    :param source: Source to scan, Lua or shell.
    :param prefix: Expression the members hang off (e.g. "live", "showSpacePosition").
    :return: Member names used.
    """
    members: set[str] = set()
    for match in re.finditer(rf"\b{re.escape(prefix)}\.(\w+)", source):
        members.add(match.group(1))
    return members


class DrawsOnlyThroughLiveModuleTest(unittest.TestCase):
    """Test that the demo and the benchmark draw no dots of their own."""

    def test_demo_draws_no_dot_shapes(self) -> None:
        """Ensure show_space_position_demo.lua draws no element type the live dots draw beyond its panel's."""
        dot_types = element_types(read(LIVE_PATH)) - PANEL_ELEMENT_TYPES
        self.assertEqual(element_types(read(DEMO_PATH)) & dot_types, set())

    def test_benchmark_draws_no_elements(self) -> None:
        """Ensure show_space_position_benchmark.lua draws no canvas element of its own."""
        self.assertEqual(element_types(read(BENCHMARK_PATH)), set())

    def test_benchmark_builds_no_canvas(self) -> None:
        """Ensure show_space_position_benchmark.lua builds no canvas of its own."""
        self.assertNotIn("hs.canvas.new", read(BENCHMARK_PATH))


class CopiesNoLiveConstantsTest(unittest.TestCase):
    """Test that the demo and the benchmark copy none of the live module's constants."""

    def test_demo_copies_no_constants(self) -> None:
        """Ensure show_space_position_demo.lua assigns no constant name the live module assigns."""
        self.assertEqual(constant_names(read(DEMO_PATH)) & constant_names(read(LIVE_PATH)), set())

    def test_benchmark_copies_no_constants(self) -> None:
        """Ensure show_space_position_benchmark.lua assigns no constant name the live module assigns."""
        self.assertEqual(constant_names(read(BENCHMARK_PATH)) & constant_names(read(LIVE_PATH)), set())


class UsesExistingFunctionsTest(unittest.TestCase):
    """Test that every function the demo and the benchmark call still exists where they call it."""

    def setUp(self) -> None:
        """Read what the live module and the benchmark module define."""
        self.live_members = defined_members(read(LIVE_PATH), "showSpacePosition")
        self.benchmark_members = defined_members(read(BENCHMARK_PATH), "showSpacePositionBenchmark")

    def test_demo_calls_live_functions(self) -> None:
        """Ensure show_space_position_demo.lua reaches only members the live module defines."""
        self.assertLessEqual(used_members(read(DEMO_PATH), "live"), self.live_members)

    def test_benchmark_calls_live_functions(self) -> None:
        """Ensure show_space_position_benchmark.lua reaches only members the live module defines."""
        self.assertLessEqual(used_members(read(BENCHMARK_PATH), "live"), self.live_members)

    def test_benchmark_runner_calls_live_functions(self) -> None:
        """Ensure show_space_position_benchmark.sh reaches only members the live module defines."""
        self.assertLessEqual(used_members(read(BENCHMARK_RUNNER_PATH), "showSpacePosition"), self.live_members)

    def test_benchmark_runner_calls_benchmark_functions(self) -> None:
        """Ensure show_space_position_benchmark.sh reaches only members the benchmark module defines."""
        used = used_members(read(BENCHMARK_RUNNER_PATH), "require('show_space_position_benchmark')")
        self.assertLessEqual(used, self.benchmark_members)

    def test_benchmark_runner_calls_something(self) -> None:
        """Ensure show_space_position_benchmark.sh starts and stops the benchmark module, so the checks above aren't vacuous."""
        used = used_members(read(BENCHMARK_RUNNER_PATH), "require('show_space_position_benchmark')")
        self.assertEqual(used, {"start", "stop"})

    def test_demo_and_benchmark_bind_live_module(self) -> None:
        """Ensure show_space_position_demo.lua and show_space_position_benchmark.lua bind `live` to the live module, so the checks above read its calls."""
        for path in (DEMO_PATH, BENCHMARK_PATH):
            with self.subTest(path=path.name):
                self.assertIn("local live = showSpacePosition\n", read(path))


if __name__ == "__main__":
    unittest.main()
