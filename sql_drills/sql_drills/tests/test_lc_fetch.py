"""Fetching a statement by slug, with the coach's own program."""

from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

import sql_drills as sd
from sql_drills import _lc_run

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture
def program(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> Path:
    """The returned path is where the coach's program would be."""
    path = tmp_path / "leetcode-coach"
    monkeypatch.setattr(_lc_run, "PROGRAM", path)
    return path


def _script(path: Path, body: str) -> None:
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)


def test_the_program_fetches(program: Path) -> None:
    _script(program, 'echo "$@"')
    assert _lc_run.default_fetch("two-sum", "mysql") == "fetch two-sum --lang mysql"


def test_the_program_refuses_unknown_or_premium(program: Path) -> None:
    _script(program, "exit 2")
    with pytest.raises(sd.ProblemUnavailableError, match="premium"):
        _lc_run.default_fetch("nope", "mysql")


def test_the_programs_failure_is_shown(program: Path) -> None:
    _script(program, "echo 'fetch failed: offline' >&2; exit 1")
    with pytest.raises(sd.ProblemUnavailableError, match="offline"):
        _lc_run.default_fetch("x", "mysql")


def test_a_program_that_cannot_start_is_unavailable(program: Path) -> None:
    program.write_text("not a program")
    with pytest.raises(sd.ProblemUnavailableError, match="failed"):
        _lc_run.default_fetch("x", "mysql")


@pytest.mark.usefixtures("program")
def test_without_the_program_a_fetch_is_unavailable() -> None:
    with pytest.raises(sd.ProblemUnavailableError, match="is missing"):
        _lc_run.default_fetch("x", "mysql")


def test_a_single_odd_token_is_a_statement_not_a_slug() -> None:
    with pytest.raises(sd.NoExamplesError):
        sd.run_problem("Example", "x", "mysql")
