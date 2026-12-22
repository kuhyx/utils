"""The font mirror: exactly the paths a Flutter bundle names, each fetched once."""

from __future__ import annotations

from pathlib import Path

from site_app import fonts


def test_mirror_fetches_what_the_bundle_names_once(tmp_path: Path) -> None:
    dist, into = tmp_path / "dist", tmp_path / "fonts"
    dist.mkdir()
    (dist / "main.dart.js").write_text('x="roboto/v32/KFO_a-1.woff2";y="notosans/v9/b.2.woff2";z="img/v2.png"')
    (dist / "main.dart.wasm").write_bytes(b"\0roboto/v32/KFO_a-1.woff2\0")
    asked: list[str] = []

    def get(path: str) -> bytes:
        asked.append(path)
        return path.encode()

    assert fonts.mirror(dist, into, get) == 2
    assert sorted(asked) == ["notosans/v9/b.2.woff2", "roboto/v32/KFO_a-1.woff2"]
    assert (into / "roboto/v32/KFO_a-1.woff2").read_bytes() == b"roboto/v32/KFO_a-1.woff2"
    assert fonts.mirror(dist, into, get) == 0
    assert not list(into.rglob("*.part"))


def test_a_build_without_flutter_needs_no_fonts(tmp_path: Path) -> None:
    (tmp_path / "app.js").write_text('"roboto/v32/a.woff2"')
    assert fonts.named(tmp_path) == set()
