"""Make ``scripts/`` importable: the folder name has a hyphen, so no package."""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))


@pytest.fixture(autouse=True)
def python_programs(monkeypatch: pytest.MonkeyPatch) -> None:
    """The Python programs are meant here, also by the tests that start one."""
    monkeypatch.setenv("UTILS_GATE", "python")
