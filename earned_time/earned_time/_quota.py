# Copyright (c) 2026 Krzysztof Rudnicki
"""The tutor's weekday quota: how many minutes a full day's reward takes.

From ``TUTOR_QUOTA_FROM`` the tutor's full reward (all ``max_units``, 60 gaming
and 60 shutdown minutes) is paid for fewer minutes on most days: 15 on a
workday, 30 on Monday and Friday, 50 at the weekend. A day pays
``min(max_units, minutes * max_units // quota)`` -- scaled on the day's summed
minutes, never per row, so flooring loses at most one unit a day. Every quota
is at most ``max_units``, so the switch only ever raises what a day pays
(may land on its deploy day). Earlier days pay one unit per minute, as before.

CS2 practice (0.27.0) is scaled the same way on cs2-guard's own quota. Since
0.28.0 the lock itself says what the day asks and still owes
(:func:`~earned_time._cs2_lock.lock_day`): owed 0 pays all 45 units, else the
share of the ask that is done. Only when the lock cannot answer does the copy
(:data:`CS2_QUOTA_MINUTES`: 40 minutes on a workday, 80 on Monday and Friday,
130 at the weekend) scale the day's minutes.

From ``CS2_PLAYED_FROM`` (0.30.0) a day the lock asks nothing of (sick, free)
pays only what he plays (kuhy, 2027-01-01: "i should get bonus and move cap only
if i do something"): it owed 0 and paid all 45 units for no play, with the bank
untouched. A day the bank covers pays without play that day (0.31.0; kuhy,
2027-01-01: "if I banked and did a good job of doing the task before then I
should get a bonus"): the bank is play of an earlier day, spent on this one.
"""

from __future__ import annotations

from datetime import date
from types import MappingProxyType
from typing import TYPE_CHECKING, Final

from earned_time import _cs2_lock
from earned_time._match import cs2_match, tutor_match

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

    from earned_time._policy import CreditMatch, Earner

# From this day (a Monday, kuhy's call on 2026-10-12) the weekday quota applies.
TUTOR_QUOTA_FROM: Final = date(2026, 10, 12)
# A literal copy of ``freedays.WORKDAYS`` (Tue/Wed/Thu, ``date.weekday()``):
# importing freedays pulls in crdt-sync, and earned_time is stdlib only. A
# drift test compares the two.
WORKDAYS: Final[frozenset[int]] = frozenset({1, 2, 3})
# The rest of the week, split: Monday/Friday and the weekend.
EDGE_DAYS: Final[frozenset[int]] = frozenset({0, 4})
WEEKEND: Final[frozenset[int]] = frozenset({5, 6})
# Minutes of tutoring the full reward takes, per weekday class.
TUTOR_QUOTA_MINUTES: Final[Mapping[frozenset[int], int]] = MappingProxyType(
    {WORKDAYS: 15, EDGE_DAYS: 30, WEEKEND: 50}
)
# Verified CS2 minutes the full reward takes, per weekday class: a copy of
# cs2-guard's ``QUOTA_MINUTES`` (~/cs2-coach/guard), the minutes its lock asks.
CS2_QUOTA_MINUTES: Final[Mapping[frozenset[int], int]] = MappingProxyType(
    {WORKDAYS: 40, EDGE_DAYS: 80, WEEKEND: 130}
)
# From this day a day the lock asks nothing of pays only the minutes played on it.
CS2_PLAYED_FROM: Final = date(2027, 1, 1)


def tutor_quota_for(day: date) -> int | None:
    """Minutes the tutor's full reward takes on ``day``; ``None`` before it."""
    if day < TUTOR_QUOTA_FROM:
        return None
    weekday = day.weekday()
    return next(q for days, q in TUTOR_QUOTA_MINUTES.items() if weekday in days)


def tutor_day_units(earner: Earner, minutes: int, day: date) -> int:
    """Units ``minutes`` of tutoring pay on ``day``: scaled to its quota.

    Before ``TUTOR_QUOTA_FROM`` one unit per minute (``max_units`` still
    applied by :func:`~earned_time.resolve`); from it,
    ``min(max_units, minutes * max_units // quota)``.
    """
    quota = tutor_quota_for(day)
    if quota is None:
        return minutes
    most = earner.max_units or quota
    return earner.capped(minutes * most // quota)


def cs2_quota_for(day: date) -> int:
    """Verified CS2 minutes the full reward takes on ``day``."""
    weekday = day.weekday()
    return next(q for days, q in CS2_QUOTA_MINUTES.items() if weekday in days)


def cs2_day_units(earner: Earner, minutes: int, day: date) -> int:
    """Units ``minutes`` of CS2 pay on ``day``: ``max_units`` once the lock is met.

    The lock's answer wins: owed 0 (played, or ahead from the bank) pays
    ``max_units``, else ``(asks - owed) * max_units // asks``. Without one,
    ``minutes`` scale to the copied quota.

    From ``CS2_PLAYED_FROM`` a day the lock asks nothing of (sick, free) scales
    to the copied quota: no play, no units. What the bank covers of a day the
    lock does ask for pays, played on or not.
    """
    most = earner.max_units or 1
    lock = _cs2_lock.lock_day(day)
    if day >= CS2_PLAYED_FROM and lock is not None and lock.asks == 0:
        lock = None
    if lock is None:
        return earner.capped(minutes * most // cs2_quota_for(day))
    if lock.owed == 0:
        return most
    return earner.capped(max(0, lock.asks - lock.owed) * most // max(lock.asks, 1))


# How a day's summed row units become the units it pays, per matcher; a
# matcher without an entry pays its sum unchanged.
DAY_UNITS: Final[Mapping[CreditMatch, Callable[[Earner, int, date], int]]] = (
    MappingProxyType({tutor_match: tutor_day_units, cs2_match: cs2_day_units})
)
