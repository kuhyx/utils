# Copyright (c) 2026 Krzysztof Rudnicki
"""Shared fixtures: the HMAC key file the maturity rows are signed with."""

from __future__ import annotations

import sys
from types import SimpleNamespace
from typing import TYPE_CHECKING

import pytest

from earned_time.tests._maturity_rows import KEY

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture(autouse=True)
def _no_real_switch_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Point the leisure switch file at a missing path, never the real /etc one."""
    monkeypatch.setattr(
        "earned_time._leisure.LEISURE_FROM_PATH", tmp_path / "no_leisure_from"
    )


@pytest.fixture(autouse=True)
def _no_real_seven_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Point the 07:00 switch file at a missing path, never the real /etc one."""
    monkeypatch.setattr(
        "earned_time._seven.SEVEN_FROM_PATH", tmp_path / "no_seven_from"
    )


@pytest.fixture(autouse=True)
def _no_real_focus_project(monkeypatch: pytest.MonkeyPatch) -> None:
    """Never read the real projects.json: no project is active unless a test says."""
    monkeypatch.setitem(
        sys.modules, "focus_project", SimpleNamespace(active=lambda _day: None)
    )


@pytest.fixture(autouse=True)
def _no_real_cs2_lock(monkeypatch: pytest.MonkeyPatch) -> None:
    """Never ask the real cs2-guard: the CS2 earner falls back to its copied quota."""
    monkeypatch.setattr("earned_time._cs2_lock.lock_day", lambda _day: None)


@pytest.fixture
def key_file(tmp_path: Path) -> Path:
    """The test HMAC key, written where a test can point ``maturity`` at it."""
    path = tmp_path / "hmac.key"
    path.write_bytes(KEY)
    return path
