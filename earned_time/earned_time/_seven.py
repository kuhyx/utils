# Copyright (c) 2026 Krzysztof Rudnicki
"""The 07:00 switch: the first day the wake alarm rings at 07:00 or earlier.

From that day the shutdown ceiling is 22:00 (:func:`earned_time.earlier_by`)
and the phone ramp keeps walking the alarm down to 06:00. The date lives in
the switch file ``SEVEN_FROM_PATH``, written once by wake-alarm's root helper
(``wake-alarm-seven-latch``, always tomorrow's date, never overwritten) the
first time the PC resolves a phone alarm at 07:00 or earlier. Without a
readable file it is the parked ``SEVEN_FROM``: never.
"""

from __future__ import annotations

from datetime import date
from pathlib import Path
from typing import Final

from earned_time._switch import switch_day

# Parked: only the switch file moves it, so it is never a same-day cut.
SEVEN_FROM: Final = date.max
# One line ``YYYY-MM-DD``, root:root 0644, same contract as the leisure switch.
SEVEN_FROM_PATH: Final = Path("/etc/wake-alarm/seven_from")


def seven_from(path: Path | None = None) -> date:
    """The first day on the 07:00 schedule: the switch file's date, else never.

    Looks ``SEVEN_FROM_PATH`` up at call time (so tests can redirect it) and
    reads it afresh each call. Never raises.
    """
    return switch_day(SEVEN_FROM_PATH if path is None else path, SEVEN_FROM)
