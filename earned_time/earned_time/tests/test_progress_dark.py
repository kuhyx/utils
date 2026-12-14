# Copyright (c) 2026 Krzysztof Rudnicki
"""Dark by default: with no progress row every answer is 0.23.0's, bit for bit.

``_golden_0_23_0.json`` pins a digest per (registry, day) of every resolution
over a grid of answers, sick and leisure switches, produced by 0.23.0 itself
(``_grid_dump.py``). The live oracle re-derives it from an installed 0.23.0
when the interpreter has one, in a subprocess so ``sys.path`` stays untouched.
The one exception is the review from ``REVIEW_PROGRESS_FROM``: a credited
review with no row pays nothing, so the grid asks it only no or unknown there.
From ``CS2_FROM`` (0.27.0) CS2 practice joins the registry, so those grid days
resolve differently on purpose: only the days before it are pinned.
"""

from __future__ import annotations

from functools import cache
import json
import os
from pathlib import Path
import subprocess
import sys

import pytest

from earned_time._ladder import CS2_FROM

from earned_time.tests._grid_dump import dump as _dump

HERE = Path(__file__).parent
GOLDEN = json.loads((HERE / "_golden_0_23_0.json").read_text(encoding="utf-8"))
OLD = "0.23.0"


@cache
def _grid(mode: str) -> dict[str, str]:
    """The grid once per run: ``default`` (no argument), ``empty`` ({}) or ``none``."""
    kwargs = {"default": {}, "empty": {"progress": {}}, "none": {"progress": None}}[mode]
    return _dump(**kwargs)


def _pinned(key: str) -> bool:
    """A grid key (``registry|YYYY-MM-DD``) whose day is still 0.23.0's."""
    return key.rsplit("|", 1)[-1] < CS2_FROM.isoformat()


def _differing(got: dict[str, str]) -> list[str]:
    golden = {k: v for k, v in GOLDEN.items() if _pinned(k)}
    mine = {k: v for k, v in got.items() if _pinned(k)}
    return sorted(k for k in golden if mine.get(k) != golden[k]) + sorted(
        set(mine) - set(golden)
    )


def test_cs2_days_differ_from_the_pin_only_from_cs2_from() -> None:
    got = _grid("default")
    changed = [k for k in GOLDEN if got.get(k) != GOLDEN[k]]
    assert changed
    assert all(not _pinned(k) for k in changed)


def test_no_progress_resolve_equals_the_0_23_0_result_for_every_registry() -> None:
    assert _differing(_grid("default")) == []


def test_an_empty_progress_map_resolves_as_no_map() -> None:
    assert _differing(_grid("empty")) == []
    assert _differing(_grid("none")) == []


def test_the_installed_0_23_0_agrees_with_the_pin(tmp_path: Path) -> None:
    env = {k: v for k, v in os.environ.items() if k != "PYTHONPATH"}
    probe = subprocess.run(
        [
            sys.executable,
            "-P",
            "-c",
            "import importlib.metadata as m; print(m.version('earned-time'))",
        ],
        capture_output=True,
        text=True,
        check=False,
        cwd=tmp_path,
        env=env,
    )
    if probe.stdout.strip() != OLD:
        pytest.skip(f"no installed earned-time {OLD} to ask")
    oracle = subprocess.run(
        [sys.executable, "-P", str(HERE / "_grid_dump.py")],
        capture_output=True,
        text=True,
        check=True,
        cwd=tmp_path,
        env=env,
    )
    assert json.loads(oracle.stdout) == GOLDEN
