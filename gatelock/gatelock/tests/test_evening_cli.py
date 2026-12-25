# Copyright (c) 2026 Krzysztof Rudnicki
"""The chain's process edges: gate subprocesses, production paths, the unit."""

from __future__ import annotations

from pathlib import Path
import runpy
import subprocess
import sys
import time
from unittest import mock

import pytest

from gatelock import evening_chain as chain


def _gate(body: str) -> tuple[str, ...]:
    return (sys.executable, "-c", body)


# Says when it is ready to be asked, so that no test depends on a start time.
_STAYS = """
import pathlib, signal, sys, time
def asked(*_):
    pathlib.Path(sys.argv[1]).write_text("charge")
    if sys.argv[2] == "ends":
        sys.exit(0)
signal.signal(signal.SIGTERM, asked)
pathlib.Path(sys.argv[1]).write_text("up")
while True:
    time.sleep(0.01)
"""


def _run_until_up(note: Path, answer: str) -> int | None:
    """Run the staying gate with a cutoff that comes once it is up."""
    real = subprocess.Popen.wait

    def wait(gate: subprocess.Popen[bytes], timeout: float | None = None) -> int:
        if timeout != 3600:
            return real(gate, timeout)
        while not note.exists() or note.read_text() != "up":
            time.sleep(0.01)
        raise subprocess.TimeoutExpired(gate.args, timeout)

    with mock.patch.object(subprocess.Popen, "wait", wait):
        return chain.subprocess_runner((*_gate(_STAYS), str(note), answer), 3600)


def test_subprocess_runner_returns_the_exit_code() -> None:
    assert chain.subprocess_runner(_gate("raise SystemExit(7)"), 60) == 7


def test_the_cutoff_lets_a_gate_write_its_charge(tmp_path: Path) -> None:
    note = tmp_path / "note"
    assert _run_until_up(note, "ends") is None
    assert note.read_text() == "charge"


def test_a_gate_that_stays_after_the_request_is_killed(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    monkeypatch.setattr(chain, "STOP_GRACE_S", 0.5)
    assert _run_until_up(tmp_path / "note", "stays") is None
    assert "killing it" in caplog.text


def test_subprocess_runner_unstartable_gate_is_a_failure() -> None:
    assert chain.subprocess_runner(("/no/such/gate",), 1) == 127


def test_production_sources_names_the_real_key_and_home() -> None:
    sources = chain.production_sources()
    assert str(sources.key_file) == "/etc/workout-locker/hmac.key"
    assert sources.home == Path.home()
    assert sources.free_log is None
    assert sources.sick_log is None


def test_module_entry_point_rejects_an_unknown_command() -> None:
    with (
        pytest.warns(RuntimeWarning),
        pytest.raises(SystemExit) as raised,
        mock.patch.object(sys, "argv", ["evening_chain", "bogus"]),
    ):
        runpy.run_module("gatelock.evening_chain", run_name="__main__")
    assert raised.value.code == 2


UNIT = Path(__file__).parents[2] / "systemd" / "evening-gates.service"


def test_unit_matches_the_contract() -> None:
    lines = UNIT.read_text(encoding="utf-8").splitlines()
    assert "Type=simple" in lines
    assert "Restart=no" in lines
    assert "Environment=DISPLAY=:0" in lines
    assert "Environment=XAUTHORITY=%h/.Xauthority" in lines
    assert "ExecStart=/usr/bin/python3 -m gatelock.evening_chain run" in lines
    assert "[Install]" not in lines
