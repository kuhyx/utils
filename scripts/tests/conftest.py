"""The repo fixture the gate_stamp.sh tests share."""

from __future__ import annotations

from pathlib import Path

import pytest

from gate_stamp_repo import CONFIG, make_repo


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    return make_repo(tmp_path / "r", CONFIG)
