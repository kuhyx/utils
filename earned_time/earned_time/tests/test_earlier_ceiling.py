# Copyright (c) 2026 Krzysztof Rudnicki
"""The earlier ceiling: 22:30 from EARLY_FROM, 22:00 from the 07:00 switch."""

from __future__ import annotations

from datetime import date, timedelta
from typing import TYPE_CHECKING

import pytest

from earned_time import (
    EARLY_FROM,
    EARNERS,
    SEVEN_FROM,
    base_for,
    earlier_by,
    seven_from,
    shutdown_ceiling_for,
)
import earned_time._seven as seven

if TYPE_CHECKING:
    from pathlib import Path

EVE = EARLY_FROM - timedelta(days=1)
SWITCH = date(2027, 1, 20)


@pytest.fixture
def switch_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """A real switch file holding ``SWITCH``, wired in as ``SEVEN_FROM_PATH``."""
    path = tmp_path / "seven_from"
    path.write_text(f"{SWITCH.isoformat()}\n", encoding="ascii")
    monkeypatch.setattr(seven, "SEVEN_FROM_PATH", path)
    return path


def test_early_from_is_the_day_after_the_ask() -> None:
    assert date(2026, 12, 14) == EARLY_FROM


def test_without_a_switch_file_the_ceiling_is_22_30_for_good() -> None:
    assert seven_from() == SEVEN_FROM
    assert date.max == SEVEN_FROM
    assert shutdown_ceiling_for(EVE) == 23 * 60
    assert shutdown_ceiling_for(EARLY_FROM) == 22 * 60 + 30
    assert shutdown_ceiling_for(date(2030, 1, 1)) == 22 * 60 + 30


def test_the_whole_ladder_moves_with_the_ceiling() -> None:
    assert base_for(EVE, EARNERS).shutdown_minutes == 18 * 60
    assert base_for(EARLY_FROM, EARNERS).shutdown_minutes == 17 * 60 + 30


@pytest.mark.usefixtures("switch_file")
def test_the_switch_file_moves_it_to_22_00() -> None:
    assert seven_from() == SWITCH
    assert shutdown_ceiling_for(SWITCH - timedelta(days=1)) == 22 * 60 + 30
    assert shutdown_ceiling_for(SWITCH) == 22 * 60
    assert earlier_by(SWITCH + timedelta(days=400)) == 60
    assert base_for(SWITCH, EARNERS).shutdown_minutes == 17 * 60


def test_a_switch_date_before_early_from_cannot_rewrite_history(
    switch_file: Path,
) -> None:
    switch_file.write_text("2026-10-01\n", encoding="ascii")
    assert shutdown_ceiling_for(EVE) == 23 * 60
    assert shutdown_ceiling_for(EARLY_FROM) == 22 * 60


@pytest.mark.parametrize(
    "content",
    [
        b"",
        b"garbage\n",
        b"20270120\n",
        b"2027-02-30\n",
        b"\xff\xfe",
        b"2027-01-20\n" * 9,
    ],
)
def test_a_bad_switch_file_is_parked(switch_file: Path, content: bytes) -> None:
    switch_file.write_bytes(content)
    assert seven_from() == SEVEN_FROM
    assert shutdown_ceiling_for(SWITCH) == 22 * 60 + 30


def test_a_directory_or_symlink_is_parked(
    tmp_path: Path, switch_file: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(seven, "SEVEN_FROM_PATH", tmp_path)
    assert seven_from() == SEVEN_FROM
    link = tmp_path / "link"
    link.symlink_to(switch_file)
    monkeypatch.setattr(seven, "SEVEN_FROM_PATH", link)
    assert seven_from() == SEVEN_FROM
