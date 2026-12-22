"""The shared Pyodide: unpacked whole, swapped in once, left alone after."""

from __future__ import annotations

import tarfile
from pathlib import Path

import pytest

from site_app import publish, pyodide


def test_install_unpacks_once(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = tmp_path / "src/pyodide"
    source.mkdir(parents=True)
    (source / "pyodide.js").write_text("loadPyodide();\n" * 200)
    release = tmp_path / "r.tar.bz2"
    with tarfile.open(release, "w:bz2") as tar:
        tar.add(source, "pyodide")
    monkeypatch.setattr(publish, "LIVE", tmp_path / "live")
    monkeypatch.setattr(pyodide, "URL", release.as_uri() + "?{v}")

    assert pyodide.install("1.0")
    target = tmp_path / "live/shared/pyodide"
    assert {"pyodide.js", "pyodide.js.br", "pyodide.js.gz", "VERSION"} == {p.name for p in target.iterdir()}
    assert not pyodide.install("1.0")
