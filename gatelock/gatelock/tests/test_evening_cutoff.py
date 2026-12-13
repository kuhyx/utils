# Copyright (c) 2026 Krzysztof Rudnicki
"""The chain's cutoff is the day's shutdown ceiling, never past 23:00."""

from __future__ import annotations

from datetime import date, datetime, time
from typing import TYPE_CHECKING

import earned_time
import pytest

from gatelock import evening_chain as chain
from gatelock.tests.test_evening_rows import seeded, write_ledger

if TYPE_CHECKING:
    from pathlib import Path

EARLY_DAY = date(2026, 12, 14)


def _ceiling(minutes: int) -> object:
    return lambda _day: minutes


def test_the_cutoff_is_the_ceiling(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(earned_time, "shutdown_ceiling_for", _ceiling(22 * 60 + 30))
    assert chain.cutoff_for(EARLY_DAY) == time(22, 30)
    monkeypatch.setattr(earned_time, "shutdown_ceiling_for", _ceiling(22 * 60))
    assert chain.cutoff_for(EARLY_DAY) == time(22, 0)


@pytest.mark.parametrize("minutes", [23 * 60, 24 * 60, -1])
def test_never_past_23_00(monkeypatch: pytest.MonkeyPatch, minutes: int) -> None:
    monkeypatch.setattr(earned_time, "shutdown_ceiling_for", _ceiling(minutes))
    assert chain.cutoff_for(EARLY_DAY) == chain.CUTOFF


def test_a_failing_lookup_is_23_00(monkeypatch: pytest.MonkeyPatch) -> None:
    def boom(_day: date) -> int:
        raise LookupError

    monkeypatch.setattr(earned_time, "shutdown_ceiling_for", boom)
    assert chain.cutoff_for(EARLY_DAY) == chain.CUTOFF
    monkeypatch.delattr(earned_time, "shutdown_ceiling_for")
    assert chain.cutoff_for(EARLY_DAY) == chain.CUTOFF


def test_nothing_is_pending_from_the_early_cutoff(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(earned_time, "shutdown_ceiling_for", _ceiling(22 * 60 + 30))
    sources = seeded(tmp_path)
    for rung in chain.CHAIN:
        write_ledger(sources, rung, [])
    out: list[str] = []
    before = datetime(2026, 11, 17, 22, 29).astimezone()
    assert chain.pending(sources, lambda: before, out.append) == 0
    at = datetime(2026, 11, 17, 22, 30).astimezone()
    assert chain.pending(sources, lambda: at, out.append) == 1
