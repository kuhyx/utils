# Copyright (c) 2026 Krzysztof Rudnicki
"""CS2 practice as an earner (0.27.0): cs2-guard's verified minutes pay up to 45."""

from __future__ import annotations

from datetime import date, datetime, time, timedelta
import json
from typing import TYPE_CHECKING

import pytest

from earned_time import (
    CS2,
    CS2_FROM,
    CS2_LADDER,
    CS2_QUOTA_MINUTES,
    credit_units,
    cs2_quota_for,
    entry_signature,
    penalty_start,
)
from earned_time._registry import all_earners, earners_for

if TYPE_CHECKING:
    from pathlib import Path

KEY = b"cs2-key"
TUE = CS2_FROM  # 2026-12-15, a Tuesday
MON, FRI, SAT = TUE - timedelta(days=1), TUE + timedelta(days=3), TUE + timedelta(days=4)


def _row(day: date, entry: str, active_min: object, *, started: date | None = None) -> dict[str, object]:
    """A cs2-coach ledger row (coach.ledger.credit): ``day`` is the session's start day."""
    ended = datetime.combine(day, time(20)).astimezone().timestamp()
    row: dict[str, object] = {
        "kind": "credit",
        "entry_id": entry,
        "day": (started or day).isoformat(),
        "created_at": ended,
        "amount": 1,
        "detail": {"drill": "strafe", "minutes": 10, "active_min": active_min, "ended_at": ended},
    }
    return {**row, "hmac": entry_signature(row, KEY)}


def _units(tmp_path: Path, day: date, rows: list[dict[str, object]]) -> int | None:
    ledger = tmp_path / "ledger.json"
    ledger.write_text(json.dumps({"entries": rows}), encoding="utf-8")
    key = tmp_path / "hmac.key"
    key.write_bytes(KEY)
    return credit_units(CS2, ledger, key, day)


def test_the_earner_pays_up_to_45_each_way() -> None:
    assert CS2.name == "cs2"
    assert CS2.max_units == 45
    assert CS2.penalty_from == CS2_FROM
    assert CS2.confirmed_on is None
    assert CS2.ledger == ".local/share/cs2_guard/ledger.json"
    assert CS2_LADDER["cs2"].extra == 1


@pytest.mark.parametrize(("day", "quota"), [(TUE, 40), (MON, 80), (FRI, 80), (SAT, 130)])
def test_quota_follows_cs2_guard(day: date, quota: int) -> None:
    assert cs2_quota_for(day) == quota
    assert sorted(CS2_QUOTA_MINUTES.values()) == [40, 80, 130]


@pytest.mark.parametrize(
    ("day", "minutes", "units"),
    [(TUE, 40, 45), (TUE, 20, 22), (TUE, 90, 45), (SAT, 130, 45), (SAT, 65, 22), (MON, 8, 4)],
)
def test_active_minutes_scale_to_the_quota(tmp_path: Path, day: date, minutes: int, units: int) -> None:
    assert _units(tmp_path, day, [_row(day, "s1", minutes)]) == units


def test_top_up_rows_sum_before_scaling(tmp_path: Path) -> None:
    rows = [_row(TUE, "s1", 8), *(_row(TUE, f"s1:{n}", 1) for n in range(9, 21))]
    assert _units(tmp_path, TUE, rows) == 20 * 45 // 40


def test_a_session_counts_on_the_day_it_started(tmp_path: Path) -> None:
    late = _row(TUE + timedelta(days=1), "s1", 30, started=TUE)
    assert _units(tmp_path, TUE, [late]) == 30 * 45 // 40
    assert not _units(tmp_path, TUE + timedelta(days=1), [late])


@pytest.mark.parametrize("bad", [0, -3, True, "12", None])
def test_bad_active_minutes_pay_nothing(tmp_path: Path, bad: object) -> None:
    assert not _units(tmp_path, TUE, [_row(TUE, "s1", bad)])


def test_registry_from_cs2_from_before_review() -> None:
    names = [e.name for e in earners_for(TUE)]
    assert "cs2" in names
    assert "cs2" not in [e.name for e in earners_for(MON)]
    if "review" in names:
        assert names.index("cs2") < names.index("review")
    assert CS2 in all_earners()


def test_the_floor_waits_for_the_first_real_credit() -> None:
    assert penalty_start(CS2, None) is None
    assert penalty_start(CS2, date(2026, 12, 14)) == TUE
    assert penalty_start(CS2, date(2026, 12, 20)) == date(2026, 12, 21)
