# Copyright (c) 2026 Krzysztof Rudnicki
"""The tutor's year pace (0.26.1): 250 h a year, a day's ask is its full reward."""

from __future__ import annotations

from datetime import date, datetime, time, timedelta
import json
from typing import TYPE_CHECKING

import pytest

from earned_time import (
    PACE_FROM,
    TUTOR,
    YEAR_TARGET_MINUTES,
    credit_units,
    daily_minutes,
    entry_signature,
    tutor_quota_on,
    year_asks,
)
from earned_time._year_pace import ASK_CAP_MINUTES, ask_on, weight, year_target

if TYPE_CHECKING:
    from pathlib import Path

KEY = b"pace-key"
MON = PACE_FROM  # 2026-12-14, a Monday
TUE = MON + timedelta(days=1)
WED = TUE + timedelta(days=1)
THU = TUE + timedelta(days=2)


def _at(day: date, minute: int = 0) -> float:
    start = datetime.combine(day, time(17)).astimezone()
    return (start + timedelta(minutes=minute)).timestamp()


def _row(day: date, entry: str, minutes: int, minute: int = 0) -> dict[str, object]:
    ended = _at(day, minute)
    row: dict[str, object] = {
        "kind": "credit",
        "entry_id": entry,
        "day": day.isoformat(),
        "created_at": ended,
        "detail": {"ended_at": ended, "minutes": minutes},
    }
    return {**row, "hmac": entry_signature(row, KEY)}


def _ledger(tmp_path: Path, rows: list[dict[str, object]]) -> tuple[Path, Path]:
    ledger = tmp_path / "ledger.json"
    ledger.write_text(json.dumps({"entries": rows}), encoding="utf-8")
    key = tmp_path / "hmac.key"
    key.write_bytes(KEY)
    return ledger, key


# --- the pure split ------------------------------------------------------


def test_weights_follow_the_old_weekday_quotas() -> None:
    assert [weight(MON + timedelta(days=n)) for n in range(7)] == [
        30, 15, 15, 15, 30, 50, 50,
    ]  # fmt: skip


def test_year_target_starts_at_pace_from() -> None:
    assert year_target(2025) == 0
    assert year_target(2026) == 681  # the weighted share of 14-31 December
    assert year_target(2027) == YEAR_TARGET_MINUTES == 15_000


def test_nothing_before_pace_from() -> None:
    assert year_asks({}, MON - timedelta(days=1)) == {}
    assert ask_on({}, MON - timedelta(days=1)) is None


def test_first_days_split_the_share_by_weight() -> None:
    asks = year_asks({}, THU)
    assert asks == {MON: 43, TUE: 23, WED: 24, THU: 25}


def test_a_short_day_is_spread_over_the_rest_of_the_year() -> None:
    sat = MON + timedelta(days=5)
    rest = {TUE.isoformat(): 22, WED.isoformat(): 21, THU.isoformat(): 21}
    rest["2026-12-18"] = 42
    paid = year_asks({MON.isoformat(): 43, **rest}, sat)
    short = year_asks({MON.isoformat(): 0, **rest}, sat)
    assert paid[sat] == 70
    assert short[sat] == 76  # Monday's 43, spread by weight on 13 days


def test_extra_minutes_do_not_lower_the_next_ask() -> None:
    """Past the ask, minutes are the carry bank's: they pay as carry rows."""
    assert year_asks({MON.isoformat(): 500}, TUE)[TUE] == 22
    assert year_asks({MON.isoformat(): 43}, TUE)[TUE] == 22


def test_met_from_assumes_each_day_pays_its_ask() -> None:
    planned = year_asks({}, date(2026, 12, 31), met_from=MON)
    assert sum(planned.values()) == year_target(2026)
    assert max(planned.values()) < ASK_CAP_MINUTES


def test_no_ask_passes_the_daily_cap() -> None:
    asks = year_asks({}, date(2026, 12, 31))
    assert asks[date(2026, 12, 31)] == ASK_CAP_MINUTES


def test_a_year_owes_its_shortfall_to_the_next() -> None:
    jan1 = date(2027, 1, 1)
    met = year_asks({}, date(2026, 12, 31), met_from=MON)
    totals = {day.isoformat(): ask for day, ask in met.items()}
    assert year_asks(totals, jan1)[jan1] == 43
    assert year_asks({}, jan1)[jan1] == 45  # the unpaid 681 move in


# --- the ledger read -----------------------------------------------------


def test_daily_minutes_sums_each_day_once_per_id(tmp_path: Path) -> None:
    ledger, key = _ledger(
        tmp_path,
        [
            _row(TUE, "s-m10", 10),
            _row(TUE, "s-m10", 12),  # a replay pays its smallest
            _row(TUE, "s-m15", 5, 5),
            _row(WED, "t-m7", 7),
        ],
    )
    assert daily_minutes(TUTOR, ledger, key, TUE, WED) == {
        TUE.isoformat(): 15,
        WED.isoformat(): 7,
    }
    assert daily_minutes(TUTOR, ledger, key, WED, WED) == {WED.isoformat(): 7}


def test_daily_minutes_unreadable_is_none(tmp_path: Path) -> None:
    ledger, _ = _ledger(tmp_path, [])
    assert daily_minutes(TUTOR, ledger, tmp_path / "no.key", TUE, WED) is None


def test_quota_before_pace_from_is_the_weekday_quota(tmp_path: Path) -> None:
    ledger, key = _ledger(tmp_path, [])
    assert tutor_quota_on(ledger, key, date(2026, 12, 13)) == 50  # a Sunday


def test_quota_follows_the_ledger(tmp_path: Path) -> None:
    ledger, key = _ledger(tmp_path, [_row(MON, "s-m43", 43), _row(TUE, "t-m22", 22)])
    assert tutor_quota_on(ledger, key, MON) == 43
    assert tutor_quota_on(ledger, key, WED) == 21  # on pace, the early ceilings paid ahead
    (tmp_path / "empty").mkdir()
    empty, _ = _ledger(tmp_path / "empty", [])
    assert tutor_quota_on(empty, key, THU) == 25  # three days left unfilled
    assert tutor_quota_on(ledger, tmp_path / "no.key", THU) is None


# --- the reward ----------------------------------------------------------


def test_the_ask_pays_the_full_reward(tmp_path: Path) -> None:
    ledger, key = _ledger(tmp_path, [_row(MON, "s-m43", 43)])
    assert credit_units(TUTOR, ledger, key, MON) == 60


def test_part_of_the_ask_pays_its_share(tmp_path: Path) -> None:
    ledger, key = _ledger(tmp_path, [_row(MON, "s-m21", 21)])
    assert credit_units(TUTOR, ledger, key, MON) == 29  # 21 * 60 // 43


def test_a_short_day_raises_the_next_days_price(tmp_path: Path) -> None:
    ledger, key = _ledger(tmp_path, [_row(THU, "u-m22", 22)])
    assert credit_units(TUTOR, ledger, key, THU) == 52  # 22 * 60 // 25


def test_a_zero_ask_pays_in_full(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr("earned_time._credits.tutor_quota_on", lambda *_: 0)
    ledger, key = _ledger(tmp_path, [])
    assert credit_units(TUTOR, ledger, key, TUE) == 60


def test_an_unreadable_history_pays_nothing(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr("earned_time._credits.tutor_quota_on", lambda *_: None)
    ledger, key = _ledger(tmp_path, [_row(TUE, "s-m22", 22)])
    assert credit_units(TUTOR, ledger, key, TUE) is None
