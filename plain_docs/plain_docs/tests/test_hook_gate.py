"""The gate lets non-docs go at once and hands docs to the full check."""

from __future__ import annotations

import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import pytest

from plain_docs import hook, hook_gate, scope


def edit(path: object) -> bytes:
    """Build the hook JSON of one edit."""
    return json.dumps({"tool_name": "Edit", "tool_input": {"file_path": path}}).encode()


def gate(raw: bytes, script: str = hook_gate.__file__) -> subprocess.CompletedProcess[bytes]:
    """Run the gate as Claude Code does."""
    return subprocess.run(
        [sys.executable, "-S", "-s", script], input=raw, capture_output=True, check=False, timeout=120
    )


def installed_gate(root: Path) -> str:
    """Lay the gate out as in the checkout, with a full check that runs this Python."""
    package = Path(hook_gate.__file__).parent
    full = root / "scripts" / "plain_docs_hook.sh"
    full.parent.mkdir()
    full.write_text(f'#!/bin/sh\nPYTHONPATH="{package.parent}" exec "{sys.executable}" -m plain_docs.hook "$@"\n')
    full.chmod(0o755)
    folder = root / "plain_docs" / "plain_docs"
    folder.mkdir(parents=True)
    return shutil.copy(hook_gate.__file__, folder)


def test_the_full_check_is_there() -> None:
    """The gate starts a file of this checkout."""
    assert os.access(hook_gate.FULL_CHECK, os.X_OK)


def test_suffixes_match_the_scope() -> None:
    """The gate must not drop a file the full check would read."""
    assert set(hook_gate.DOC_SUFFIXES) == scope.DOC_SUFFIXES


@pytest.mark.parametrize("raw", [edit("/x/a.py"), edit(None), b"no json", b"[]", b"{}"])
def test_no_doc_ends_here(raw: bytes) -> None:
    """Anything but a doc gives no output and exit 0."""
    done = gate(raw)
    assert (done.returncode, done.stdout, done.stderr) == (0, b"", b"")


def test_a_bad_doc_wakes_the_session(tmp_path: Path, tmp_path_factory: pytest.TempPathFactory) -> None:
    """A doc that breaks a rule: exit 2, the report on stderr."""
    script = installed_gate(tmp_path_factory.mktemp("installed"))
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    doc = tmp_path / "README.MD"
    doc.write_text("Notwithstanding organizational considerations, implementation methodologies proliferate.\n")
    done = gate(edit(str(doc)), script)
    assert done.returncode == 2, done
    assert done.stdout == b""
    assert b"break the plain rules" in done.stderr


def test_without_rewake_it_still_blocks(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    """The plain hook keeps its JSON answer."""
    doc = tmp_path / "a.md"
    doc.write_text("x\n")
    monkeypatch.setattr(sys, "argv", ["plain-docs-hook"])
    monkeypatch.setattr(sys, "stdin", io.StringIO(edit(str(doc)).decode()))
    monkeypatch.setattr(hook, "report", lambda _path: "bad")
    monkeypatch.setattr(scope, "in_git", lambda _path: True)
    assert hook.main() == 0
    assert json.loads(capsys.readouterr().out) == {"decision": "block", "reason": "bad"}
