#!/usr/bin/env python3
"""
Play a macOS system sound unless any Claude session chimed moments ago.

Sessions often finish or go idle together and each one's hook chimes, so a
shared stamp under a lock collapses near-simultaneous chimes into one. An
urgent chime plays over a recent ordinary one, since that one said nothing about
the session now blocked; only another urgent chime collapses it.

Each chime, played or debounced, gets a timestamped line in the window-state
log beside the Notification events, so a missed ping can be traced:

  tail -f ~/.cache/claude-state-hook/announce_window_state.log

Usage:
  play_chime_unless_recent.py <sound> [--times <count>] [--volume <multiple>] [--urgent]

  <sound> is a name in /System/Library/Sounds (e.g. Glass).

Example:
  play_chime_unless_recent.py "Glass"
  play_chime_unless_recent.py "Submarine" --times 2 --volume 2 --urgent
"""

import argparse
import fcntl
import subprocess
import time

from announce_window_state_scripting import log
from terminal_tty import STATE_DIR

# Treat chimes this close together as one alert; past it, a second chime is news.
DEBOUNCE_SECONDS = 5

# Hold the last chime's time, followed by `URGENT_MARK` when it was urgent.
STAMP_FILE = STATE_DIR / "last_chime"
URGENT_MARK = "urgent"


def claim_chime(urgent: bool) -> bool:
    """
    Stamp a chime now unless one at least as urgent was stamped within `DEBOUNCE_SECONDS`.

    Holds an exclusive lock across the read and the write, so two hooks firing
    at the same instant can't both see a stale stamp and both chime.

    :param urgent: True when the chime may play over a recent ordinary one.
    :return: True when the caller should play its sound.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    now = time.time()

    with open(STAMP_FILE, "a+") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        handle.seek(0)

        last_time, _, last_mark = handle.read().strip().partition(" ")

        try:
            last_chime = float(last_time)
        except ValueError:
            last_chime = 0.0

        is_recent = now - last_chime < DEBOUNCE_SECONDS
        outranks_last = urgent and last_mark != URGENT_MARK

        if is_recent and not outranks_last:
            return False

        handle.seek(0)
        handle.truncate()

        if urgent:
            handle.write(f"{now} {URGENT_MARK}")
        else:
            handle.write(str(now))

    return True


def play_sound(
    sound: str,
    times: int,
    volume: float,
) -> int:
    """
    Play a system sound back to back, stopping at the first failure.

    :param sound: Name in /System/Library/Sounds (e.g. "Glass").
    :param times: How many times to play it.
    :param volume: Multiple of the sound's normal volume.
    :return: Exit code of the last `afplay` run.
    """
    exit_code = 0

    for _ in range(times):
        result = subprocess.run(
            args=[
                "afplay",
                "--volume",
                str(volume),
                f"/System/Library/Sounds/{sound}.aiff",
            ],
            check=False,
        )
        exit_code = result.returncode

        if exit_code != 0:
            break

    return exit_code


def main() -> None:
    """Play the sound the command line names, unless a recent chime covers it."""
    parser = argparse.ArgumentParser()
    parser.add_argument("sound")
    parser.add_argument("--times", type=int, default=1)
    parser.add_argument("--volume", type=float, default=1)
    parser.add_argument("--urgent", action="store_true")
    args = parser.parse_args()

    if not claim_chime(urgent=args.urgent):
        log(f"chime {args.sound} skipped: another chime played within {DEBOUNCE_SECONDS}s")
        return

    exit_code = play_sound(sound=args.sound, times=args.times, volume=args.volume)
    log(f"chime {args.sound} played (afplay exit {exit_code})")


if __name__ == "__main__":
    main()
