# Copyright (c) 2026 Krzysztof Rudnicki
"""The tutor's year pace (0.32.0): N hours a year, split day by day.

Like book-guard's yearly pages. From ``PACE_FROM`` the tutor's full reward
takes the day's *ask* instead of the weekday quota. Each dawn the ask is
``ceil(owed * weight(day) / rest)``: ``owed`` is what the year still needs,
``rest`` the summed weekday weights of the days left in the year, today too.
A day counts at most its ask toward ``owed``; what it leaves unfilled is
spread over the rest of the year by the next dawns, and what the year still
owes on 31 December moves to the next year (book-guard's December). Minutes
past the ask are the tutor's carry bank's (it pays the next days' asks first,
as carry rows, which count here like any credit). Nothing moves the ask
within its day.

From ``EXTRA_FROM`` through ``EXTRA_TO`` a day asks its share of
``EXTRA_WEEK_MINUTES`` on top, split by the same weights. The extra a day pays
counts toward the year, but only from the day after ``EXTRA_TO``: until then it
lowers no ask, and then the rest of the year asks less, spread by weight. Extra
left undone is not asked again.

Pure: per-day minute totals in, asks out. The ledger read is
:func:`earned_time._credits.daily_minutes`.
"""

from __future__ import annotations

from datetime import date, timedelta
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from collections.abc import Mapping

# First day the year pace sets the tutor's quota: today, not tomorrow (kuhy, 2026-12-14).
PACE_FROM: Final = date(2026, 12, 14)
# kuhy, 2026-12-14: 250 h a year (about 41 minutes a day).
YEAR_TARGET_HOURS: Final = 250
YEAR_TARGET_MINUTES: Final = YEAR_TARGET_HOURS * 60
# The tutor's writer records at most 160 minutes a day (its 60 plus a
# 100-minute bank), so no day may ask more.
ASK_CAP_MINUTES: Final = 160
# Weekday weights, by ``date.weekday()`` (Mon..Sun): the old quotas' 30/15/50.
WEIGHTS: Final = (30, 15, 15, 15, 30, 50, 50)
_WEEK: Final = sum(WEIGHTS)

# kuhy, 2027-01-02: 1 h 30 more a week in the first quarter, done early: the
# year still asks 250 h.
EXTRA_FROM: Final = date(2027, 1, 3)
EXTRA_TO: Final = date(2027, 3, 31)
EXTRA_WEEK_MINUTES: Final = 90


def weight(day: date) -> int:
    """``day``'s weekday weight."""
    return WEIGHTS[day.weekday()]


def _weights(start: date, end: date) -> int:
    """The summed weights of ``start`` through ``end``."""
    total, day = 0, start
    while day <= end:
        total += weight(day)
        day += timedelta(days=1)
    return total


def year_target(year: int) -> int:
    """The minutes ``year`` asks: in ``PACE_FROM``'s year only the weighted
    share of its days from ``PACE_FROM`` on, and 0 before that year.
    """
    if year < PACE_FROM.year:
        return 0
    if year > PACE_FROM.year:
        return YEAR_TARGET_MINUTES
    end = date(year, 12, 31)
    share = _weights(PACE_FROM, end)
    return YEAR_TARGET_MINUTES * share // _weights(date(year, 1, 1), end)


def year_asks(
    totals: Mapping[str, int],
    until: date,
    *,
    met_from: date | None = None,
) -> dict[date, int]:
    """Each day's ask from ``PACE_FROM`` through ``until``.

    ``totals`` maps an ISO day to the minutes it paid (carry rows included).
    From ``met_from`` on every day is assumed to pay exactly its ask (the
    forecast's plan); before it, a day counts ``min(paid, ask)``.
    """
    out: dict[date, int] = {}
    day = PACE_FROM
    owed = rest = early = 0
    while day <= until:
        if day in {PACE_FROM, date(day.year, 1, 1)}:
            # A year's unmet minutes move to the next (book-guard's December).
            owed = year_target(day.year) + max(0, owed)
            rest = _weights(day, date(day.year, 12, 31))
        if day == EXTRA_TO + timedelta(days=1):
            owed -= early  # the extra done so far counts from here on
        w = weight(day)
        need = max(0, owed) * w
        share = min(ASK_CAP_MINUTES, -(-need // rest))
        ask = share
        if EXTRA_FROM <= day <= EXTRA_TO:
            # One rounding for both, or the week would ask about 3 more.
            both = need * _WEEK + EXTRA_WEEK_MINUTES * w * rest
            ask = min(ASK_CAP_MINUTES, -(-both // (rest * _WEEK)))
        out[day] = ask
        met = met_from is not None and day >= met_from
        paid = ask if met else min(totals.get(day.isoformat(), 0), ask)
        owed -= min(paid, share)
        early += max(0, paid - share)
        rest -= w
        day += timedelta(days=1)
    return out


def ask_on(totals: Mapping[str, int], day: date) -> int | None:
    """``day``'s ask, or ``None`` before ``PACE_FROM``."""
    return year_asks(totals, day).get(day)
