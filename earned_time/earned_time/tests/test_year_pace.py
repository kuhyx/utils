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
from earned_time import _year_pace
from earned_time._year_pace import (
    ASK_CAP_MINUTES,
    EXTRA_FROM,
    EXTRA_TO,
    ask_on,
    weight,
    year_target,
)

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


# --- the extra of early 2027 ---------------------------------------------

DEC31 = date(2027, 12, 31)
APR1 = EXTRA_TO + timedelta(days=1)


def _days(first: date, last: date) -> list[date]:
    return [first + timedelta(days=n) for n in range((last - first).days + 1)]


@pytest.fixture
def plain(monkeypatch: pytest.MonkeyPatch) -> dict[date, int]:
    """2027 as it would be without the extra, every ask met."""
    with monkeypatch.context() as patch:
        patch.setattr(_year_pace, "EXTRA_WEEK_MINUTES", 0)
        return year_asks({}, DEC31, met_from=PACE_FROM)


def _paid(asks: dict[date, int]) -> dict[str, int]:
    return {day.isoformat(): ask for day, ask in asks.items()}


def test_the_extra_is_90_a_week_from_3_january(plain: dict[date, int]) -> None:
    asks = year_asks({}, DEC31, met_from=PACE_FROM)
    before = _days(PACE_FROM, EXTRA_FROM - timedelta(days=1))
    assert [asks[d] for d in before] == [plain[d] for d in before]
    sunday, tuesday = EXTRA_FROM, EXTRA_FROM + timedelta(days=2)
    assert (plain[sunday], asks[sunday]) == (71, 93)
    assert (plain[tuesday], asks[tuesday]) == (22, 28)
    for n in range(12):
        week = _days(EXTRA_FROM, EXTRA_FROM + timedelta(days=6))
        week = [d + timedelta(days=7 * n) for d in week]
        assert abs(sum(asks[d] - plain[d] for d in week) - 90) <= 4


def test_the_extra_lowers_the_days_from_1_april(plain: dict[date, int]) -> None:
    asks = year_asks({}, DEC31, met_from=PACE_FROM)
    year = _days(date(2027, 1, 1), DEC31)
    assert sum(asks[d] for d in year) == year_target(2027)
    assert sum(plain[d] for d in year) == year_target(2027)
    weeks = [_days(d, d + timedelta(days=6)) for d in _days(APR1, DEC31)[::7]]
    less = [sum(plain[d] - asks[d] for d in week) for week in weeks[:39]]
    assert 28 <= sum(less) / len(less) <= 30
    assert set(less[:26]) <= {27, 28, 29, 30}  # April to September
    assert min(less) >= 27  # asks round up, so December takes off a bit more


def test_done_extra_lowers_no_ask_before_april(plain: dict[date, int]) -> None:
    """Done or left out, the extra changes no other ask of the quarter."""
    done = _paid(year_asks({}, EXTRA_TO, met_from=PACE_FROM))
    none = _paid({day: ask for day, ask in plain.items() if day <= EXTRA_TO})
    assert year_asks(done, EXTRA_TO) == year_asks(none, EXTRA_TO)


def test_only_extra_that_was_done_counts(plain: dict[date, int]) -> None:
    none = _paid({day: ask for day, ask in plain.items() if day <= EXTRA_TO})
    after = year_asks(none, DEC31, met_from=APR1)
    assert all(after[d] == plain[d] for d in _days(APR1, DEC31))
    some = dict(none)
    some[EXTRA_FROM.isoformat()] += 10
    partly = year_asks(some, DEC31, met_from=APR1)
    saved = sum(after[d] - partly[d] for d in _days(APR1, DEC31))
    assert saved == 10


def test_the_extra_respects_the_daily_cap() -> None:
    asks = year_asks({}, EXTRA_TO)
    assert max(asks.values()) <= ASK_CAP_MINUTES


def test_the_extra_ends_with_its_year(plain: dict[date, int]) -> None:
    jan1 = date(2028, 1, 1)
    full = _paid(year_asks({}, DEC31, met_from=PACE_FROM))
    assert year_asks(full, jan1)[jan1] == year_asks(_paid(plain), jan1)[jan1]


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
