"""gate_budget: stops in time, keeps failures, and says what was left out."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

PLUGIN_DIR = Path(__file__).resolve().parents[1]
SLOW = "import time\nimport pytest\n\n@pytest.mark.parametrize('n', range(40))\n"
MODES = pytest.mark.parametrize("extra", [[], ["-n", "2"]], ids=["plain", "xdist"])


def _run(folder: Path, body: str, *args: str) -> subprocess.CompletedProcess[str]:
    # The bodies count on their order, so a pytest-randomly on this PC must not shuffle them.
    (folder / "test_x.py").write_text(body, encoding="utf-8")
    return subprocess.run(
        [sys.executable, "-m", "pytest", "-q", "-p", "gate_budget",
         "-p", "no:cacheprovider", "-p", "no:randomly", *args],
        cwd=folder, env={"PYTHONPATH": str(PLUGIN_DIR), "PATH": "/usr/bin:/bin"},
        capture_output=True, text=True, check=False, timeout=30,
    )


@MODES
def test_a_run_out_of_time_passes_and_names_the_rest(tmp_path, extra):
    body = SLOW + "def test_a(n):\n    time.sleep(0.1)\n"
    done = _run(tmp_path, body, "--gate-budget=0.5", *extra)
    assert done.returncode == 0, done.stdout + done.stderr
    assert "of 40 tests ran in 0.5 s" in done.stdout
    assert "are left to CI" in done.stdout


@MODES
def test_a_failure_before_the_end_still_fails(tmp_path, extra):
    body = SLOW + "def test_a(n):\n    time.sleep(0.1)\n    assert n != 1\n"
    done = _run(tmp_path, body, "--gate-budget=0.5", *extra)
    assert done.returncode == 1, done.stdout + done.stderr


def test_a_run_that_fits_is_left_alone(tmp_path):
    done = _run(tmp_path, "def test_a():\n    pass\n", "--gate-budget=20")
    assert done.returncode == 0
    assert "left to CI" not in done.stdout
