# Copyright (c) 2026 Krzysztof Rudnicki
"""0.28.0: the CS2 earner pays on what cs2-guard's lock asks and still owes."""

from __future__ import annotations

from datetime import date
import json
import subprocess
from typing import TYPE_CHECKING

import pytest

from earned_time import CS2, CS2_PLAYED_FROM, _cs2_lock
from earned_time._cs2_lock import LockDay
from earned_time.tests.test_cs2 import SAT, _row, _units

if TYPE_CHECKING:
    from pathlib import Path

# The real module function: conftest stubs ``_cs2_lock.lock_day`` for every test.
REAL_LOCK_DAY = _cs2_lock.lock_day
DAY = date(2026, 12, 19)


def _reply(**row: object) -> str:
    return json.dumps([{"day": DAY.isoformat(), "bank": 0, **row}])


@pytest.mark.parametrize(
    ("lock", "units"),
    [
        # 2026-12-19: 44 of 130 played, the bank covers the rest: the full 45, not 15.
        (LockDay(asks=130, owed=0), 45),
        (LockDay(asks=130, owed=65), 22),
        (LockDay(asks=130, owed=130), 0),
        (LockDay(asks=0, owed=0), 45),
    ],
)
def test_the_lock_decides_the_day(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, lock: LockDay, units: int
) -> None:
    monkeypatch.setattr(_cs2_lock, "lock_day", lambda _day: lock)
    assert _units(tmp_path, SAT, [_row(SAT, "s1", 44)]) == units


def test_without_the_lock_the_copy_scales(tmp_path: Path) -> None:
    assert _units(tmp_path, SAT, [_row(SAT, "s1", 44)]) == 44 * 45 // 130


def test_a_day_the_bank_covers_pays_in_full(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Minutes played past a day's ask (capped at 45 there) pay on the day they cover."""
    monkeypatch.setattr(_cs2_lock, "lock_day", lambda _day: LockDay(130, 0))
    assert _units(tmp_path, SAT, []) == CS2.max_units == 45



@pytest.mark.parametrize(
    ("lock", "minutes", "units"),
    [
        # 2027-01-01 (a Friday, sick): the lock asked 0, he played 0, and it paid 45.
        (LockDay(asks=0, owed=0), 0, 0),
        (LockDay(asks=0, owed=0), 20, 20 * 45 // 80),
        (LockDay(asks=0, owed=0), 80, 45),
        # The bank covers all, part or nothing of a day without play: that share (0.31.0).
        (LockDay(asks=85, owed=0), 0, 45),
        (LockDay(asks=139, owed=30), 0, 109 * 45 // 139),
        (LockDay(asks=85, owed=85), 0, 0),
        # A day he played: the same.
        (LockDay(asks=85, owed=0), 20, 45),
        (LockDay(asks=90, owed=45), 20, 22),
        (None, 0, 0),
        (None, 40, 22),
    ],
)
def test_a_banked_day_pays_and_an_unasked_one_only_for_play(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    lock: LockDay | None,
    minutes: int,
    units: int,
) -> None:
    """kuhy, 2027-01-01: the bonus takes doing something, that day or before it (the bank)."""
    monkeypatch.setattr(_cs2_lock, "lock_day", lambda _day: lock)
    rows = [_row(CS2_PLAYED_FROM, "s1", minutes)] if minutes else []
    assert _units(tmp_path, CS2_PLAYED_FROM, rows) == units


@pytest.mark.parametrize(
    ("text", "want"),
    [
        (_reply(asks=130, owed=0), LockDay(130, 0)),
        (_reply(asks=40, owed=12), LockDay(40, 12)),
        (json.dumps([{"day": "2026-12-18", "asks": 80, "owed": 0}]), None),
        (json.dumps(["x", {"day": DAY.isoformat(), "asks": 5, "owed": 1}]), LockDay(5, 1)),
        (_reply(asks=130, owed=-1), None),
        (_reply(asks=True, owed=0), None),
        (_reply(asks="130", owed=0), None),
        (json.dumps({"day": DAY.isoformat()}), None),
        ("not json", None),
    ],
)
def test_parse(text: str, want: LockDay | None) -> None:
    assert _cs2_lock.parse(text, DAY) == want


def _fake_run(stdout: str = "", code: int = 0, error: Exception | None = None):  # noqa: ANN202
    calls: list[list[str]] = []

    def run(args: list[str], **_kw: object) -> subprocess.CompletedProcess[str]:
        calls.append(args)
        if error is not None:
            raise error
        return subprocess.CompletedProcess(args, code, stdout, "")

    return run, calls


def test_lock_day_runs_owed_for_the_day(monkeypatch: pytest.MonkeyPatch) -> None:
    run, calls = _fake_run(_reply(asks=130, owed=0))
    monkeypatch.setattr(_cs2_lock, "guard_command", lambda: "/bin/cs2-guard")
    monkeypatch.setattr(subprocess, "run", run)
    assert REAL_LOCK_DAY(DAY) == LockDay(130, 0)
    assert calls == [["/bin/cs2-guard", "owed", "--day", "2026-12-19", "--days", "1"]]


@pytest.mark.parametrize(
    "fake",
    [
        _fake_run(code=2),
        _fake_run(error=OSError("gone")),
        _fake_run(error=subprocess.TimeoutExpired("cs2-guard", 10)),
    ],
)
def test_lock_day_failures_are_unknown(monkeypatch: pytest.MonkeyPatch, fake: tuple) -> None:  # type: ignore[type-arg]
    monkeypatch.setattr(_cs2_lock, "guard_command", lambda: "/bin/cs2-guard")
    monkeypatch.setattr(subprocess, "run", fake[0])
    assert REAL_LOCK_DAY(DAY) is None


def test_lock_day_without_cs2_guard(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(_cs2_lock, "guard_command", lambda: None)
    assert REAL_LOCK_DAY(DAY) is None


def test_guard_command_path_then_local_bin(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(_cs2_lock.shutil, "which", lambda _name: "/usr/bin/cs2-guard")
    assert _cs2_lock.guard_command() == "/usr/bin/cs2-guard"
    monkeypatch.setattr(_cs2_lock.shutil, "which", lambda _name: None)
    monkeypatch.setattr(_cs2_lock.Path, "home", lambda: tmp_path)
    assert _cs2_lock.guard_command() is None
    local = tmp_path / ".local" / "bin" / "cs2-guard"
    local.parent.mkdir(parents=True)
    local.write_text("#!/bin/sh\n", encoding="utf-8")
    assert _cs2_lock.guard_command() == str(local)
