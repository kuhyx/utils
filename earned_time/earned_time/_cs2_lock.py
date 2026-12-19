# Copyright (c) 2026 Krzysztof Rudnicki
"""What cs2-guard's lock asks of a day, read from ``cs2-guard owed`` (0.28.0).

The lock's day quota is not fixed: a week's drill hours set in the coach, the
days played ahead (its bank) and the game minutes it wants all move it. A
hardcoded copy said "+30m" left on 2026-12-19 while the lock and the coach
said the day was done (44 of 130 minutes played, owed 0 from the bank). So the
CS2 earner asks the lock itself; :data:`None` (no cs2-guard, a failure, a
reply it cannot read) leaves :func:`~earned_time._quota.cs2_day_units` on its
copy.
"""

from __future__ import annotations

from datetime import date
import json
from pathlib import Path
import shutil
import subprocess
from typing import Final, NamedTuple

# Seconds the lock gets to answer; it answers in about 0.15 s.
TIMEOUT_S: Final = 10


class LockDay(NamedTuple):
    """One day as cs2-guard's lock sees it."""

    asks: int
    """Minutes the day asks (drills and games)."""
    owed: int
    """Minutes it still wants after his play and the bank; 0 when done."""


def guard_command() -> str | None:
    """The ``cs2-guard`` executable: on PATH, else ``~/.local/bin``."""
    found = shutil.which("cs2-guard")
    if found is not None:
        return found
    local = Path.home() / ".local" / "bin" / "cs2-guard"
    return str(local) if local.is_file() else None


def lock_day(day: date) -> LockDay | None:
    """``day``'s asks and owed from ``cs2-guard owed``; ``None`` if unknown."""
    command = guard_command()
    if command is None:
        return None
    try:
        done = subprocess.run(  # noqa: S603 - our own CLI, fixed arguments
            [command, "owed", "--day", day.isoformat(), "--days", "1"],
            capture_output=True,
            text=True,
            timeout=TIMEOUT_S,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if done.returncode != 0:
        return None
    return parse(done.stdout, day)


def parse(text: str, day: date) -> LockDay | None:
    """The row for ``day`` in ``cs2-guard owed``'s JSON; ``None`` if absent or bad."""
    try:
        rows = json.loads(text)
    except ValueError:
        return None
    if not isinstance(rows, list):
        return None
    for row in rows:
        if not isinstance(row, dict) or row.get("day") != day.isoformat():
            continue
        asks, owed = row.get("asks"), row.get("owed")
        if _count(asks) and _count(owed):
            return LockDay(asks, owed)
        return None
    return None


def _count(value: object) -> bool:
    """A whole, non-negative minute count (``bool`` is not one)."""
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0
