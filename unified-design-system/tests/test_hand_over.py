"""The scripts keep their path and hand over to the compiled Dart twin."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest

DESIGN = Path(__file__).resolve().parents[1]
PROGRAMS = ("palette_check", "ramp_check", "structural_check", "conformance", "logo_check", "make_logo_sheet")


@pytest.mark.parametrize("program", PROGRAMS)
def test_script_hands_over_to_its_twin(tmp_path: Path, program: str) -> None:
    gate = tmp_path / "scripts/dart_gate.sh"
    gate.parent.mkdir()
    gate.write_text('#!/bin/sh\necho "$UNIFIED_DESIGN_SYSTEM" "$@"\nexit 7\n')
    gate.chmod(0o755)
    twin = tmp_path / "dart_twin"
    twin.mkdir()
    for source in (DESIGN.parent / "dart_twin").glob("*.py"):
        (twin / source.name).write_text(source.read_text())
    script = tmp_path / "unified-design-system/scripts" / f"{program}.py"
    script.parent.mkdir(parents=True)
    script.write_text((DESIGN / "scripts" / f"{program}.py").read_text())
    env = {name: value for name, value in os.environ.items() if name != "UTILS_GATE"}
    done = subprocess.run(
        [sys.executable, str(script), "a b"], env=env, capture_output=True, text=True, check=False
    )
    assert (done.returncode, done.stderr) == (7, "")
    assert done.stdout == f"{tmp_path}/unified-design-system unified_design_system_dart {program} a b\n"
