"""The programs hand over to their Dart twin, and come back when there is none."""

from __future__ import annotations

import os
import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

import dart_twin
from site_app.dart_twin import hand_over as site_app_hand_over


def gate(tmp_path: Path, monkeypatch: pytest.MonkeyPatch, code: str) -> None:
    """A gate that runs `code` instead of the real one."""
    script = tmp_path / "gate.sh"
    script.write_text(f"#!/bin/bash\n{code}\n")
    script.chmod(0o755)
    monkeypatch.setattr(dart_twin, "GATE", script)
    monkeypatch.delenv("UTILS_GATE", raising=False)
    monkeypatch.setattr(sys, "argv", ["program.py", "a b", "--name", "x"])


def test_the_exit_code_and_the_words_go_through(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capfd: pytest.CaptureFixture[str]
) -> None:
    gate(tmp_path, monkeypatch, 'printf "%s|" "$@" "$SITE_APP_UTILS"; exit 1')
    with pytest.raises(SystemExit) as ended:
        site_app_hand_over("smoke")
    assert ended.value.code == 1
    assert capfd.readouterr().out == f"site_app_dart|site_app|smoke|a b|--name|x|{dart_twin.UTILS}|"


def test_no_compiled_program_or_the_way_back_runs_python(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    before = signal.getsignal(signal.SIGTERM)
    gate(tmp_path, monkeypatch, "exit 125")
    dart_twin.hand_over("x_dart", "x")
    assert signal.getsignal(signal.SIGTERM) is before
    gate(tmp_path, monkeypatch, "exit 1")
    monkeypatch.setenv("UTILS_GATE", "python")
    dart_twin.hand_over("x_dart", "x")


def test_a_signal_reaches_the_twin(tmp_path: Path) -> None:
    script = tmp_path / "gate.sh"
    script.write_text(f"#!/bin/bash\ntouch {tmp_path}/up\nexec sleep 60\n")
    script.chmod(0o755)
    code = (
        "from pathlib import Path; import dart_twin; "
        f"dart_twin.GATE = Path({str(script)!r}); dart_twin.hand_over('x_dart', 'x')"
    )
    env = {**os.environ, "PYTHONPATH": str(dart_twin.UTILS)}
    env.pop("UTILS_GATE", None)
    with subprocess.Popen([sys.executable, "-c", code], env=env) as program:
        while not (tmp_path / "up").exists():
            time.sleep(0.02)
        time.sleep(0.2)
        program.terminate()
        assert program.wait(10) == 128 + signal.SIGTERM
