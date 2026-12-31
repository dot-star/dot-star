#!/usr/bin/env python3
"""
Show or set when the chime for a permission prompt plays.

`chime_when_permission_request_unanswered.py` reads the timing on every prompt,
so a change reaches open sessions right away. The setting sits outside
`STATE_DIR`, whose records are cleared after a reboot.

Usage:
  set_blocked_chime_timing.py [<timing>]

Example:
  set_blocked_chime_timing.py
  set_blocked_chime_timing.py once
"""

import argparse
from pathlib import Path

TIMING_FILE = Path("~/.config/dot-star/blocked_chime_timing").expanduser()

# Map each timing to its chimes, in seconds after the prompt appears; an answer cancels the rest.
TIMINGS = {
    "immediate": [0],
    "once": [3],
    "repeat": [3, 30],
}
DEFAULT_TIMING = "repeat"


def read_timing() -> str:
    """Returns the timing in use, falling back to the default when none (or an unknown one) is set."""
    try:
        timing = TIMING_FILE.read_text().strip()
    except OSError:
        return DEFAULT_TIMING

    if timing in TIMINGS:
        return timing

    return DEFAULT_TIMING


def write_timing(timing: str) -> None:
    """
    Save the timing for every session to use.

    :param timing: One of `TIMINGS` (e.g. "once").
    """
    TIMING_FILE.parent.mkdir(parents=True, exist_ok=True)
    TIMING_FILE.write_text(f"{timing}\n")


def print_timings() -> None:
    """Print every timing with its chimes, an arrow on the one in use."""
    current = read_timing()

    for timing, chime_times in TIMINGS.items():
        marker = "  "
        if timing == current:
            marker = "→ "

        labels: list[str] = []
        for seconds in chime_times:
            labels.append(f"{seconds}s")

        print(f"{marker}{timing:<10} chimes at {', '.join(labels)}")


def main() -> None:
    """Save the timing the command line names, if any, then show them all."""
    parser = argparse.ArgumentParser(description="Show or set when the chime for a permission prompt plays.")
    parser.add_argument("timing", nargs="?", choices=list(TIMINGS))
    args = parser.parse_args()

    if args.timing is not None:
        write_timing(timing=args.timing)

    print_timings()


if __name__ == "__main__":
    main()
