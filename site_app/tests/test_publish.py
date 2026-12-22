"""Staging: the sandbox goes in, private strings and broken builds stay out."""

from __future__ import annotations

import gzip
import os
from pathlib import Path

import pytest

from repo_contract.site_app import SiteApp
from site_app import publish, scan


def app(**extra: object) -> SiteApp:
    return SiteApp("demo", "Demo", "A demo.", "tool", "true", "dist", **extra)  # type: ignore[arg-type]


def site(root: Path, script: str = "ok") -> Path:
    dist = root / "dist"
    dist.mkdir()
    (dist / "index.html").write_text("<html><head lang='x'><title>t</title></head></html>")
    (dist / "app.js").write_text(script)
    return dist


def test_sandbox_is_the_first_thing_in_head(tmp_path: Path) -> None:
    root = publish.stage(site(tmp_path), app(), tmp_path / "out")
    page = (root / "index.html").read_text()
    assert "<head lang='x'><script src=\"/apps/demo/_sandbox.js\"></script><title>" in page
    assert (root / "_sandbox.js").is_file()


@pytest.mark.parametrize(
    "text",
    [
        "https://todo.kuhy.duckdns.org/api",
        "http://192.168.1.43:8765",
        "/home/kuhy/x",
        "ghp_" + "a" * 36,
        "x.firebaseio.com",
        "kuhyx/syncs",
    ],
)
def test_private_strings_refuse(tmp_path: Path, text: str) -> None:
    with pytest.raises(publish.Refused, match="private strings"):
        publish.stage(site(tmp_path, f'"{text}"'), app(), tmp_path / "out")


def test_allow_and_public_links_pass(tmp_path: Path) -> None:
    text = "https://kuhy.duckdns.org/ github.com/kuhyx/todo-app 192.168.0.1"
    publish.stage(site(tmp_path, text), app(allow=("192.168.0.1",)), tmp_path / "out")


def test_match_across_a_chunk_border(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(scan, "CHUNK", 600)
    (tmp_path / "f").write_text("." * 595 + "/home/kuhy" + "." * 900)
    assert [hit.rule for hit in scan.scan_tree(tmp_path)] == ["home path"]


def test_no_index_refuses(tmp_path: Path) -> None:
    with pytest.raises(publish.Refused, match=r"no index\.html"):
        publish.stage(tmp_path, app(), tmp_path / "out")


def test_squeeze_keeps_only_copies_that_are_smaller(tmp_path: Path) -> None:
    (tmp_path / "big.js").write_text("let a = 1;\n" * 500)
    (tmp_path / "small.js").write_text("ok")
    (tmp_path / "noise.wasm").write_bytes(os.urandom(4096))
    publish.squeeze(tmp_path)
    assert gzip.decompress((tmp_path / "big.js.gz").read_bytes()) == (tmp_path / "big.js").read_bytes()
    names = {p.name for p in tmp_path.iterdir()}
    assert names == {"big.js", "big.js.gz", "big.js.br", "small.js", "noise.wasm"}


def test_scan_wants_key_material_after_a_pem_header(tmp_path: Path) -> None:
    """Godot's wasm holds the bare headers; a real key has a body."""
    wasm = tmp_path / "index.wasm"
    wasm.write_bytes(b"\0-----BEGIN RSA PRIVATE KEY-----\0-----BEGIN PRIVATE KEY-----\0-----END PRIVATE KEY-----\0")
    assert scan.scan_tree(tmp_path) == []
    head = b"-----BEGIN RSA PRIVATE KEY-----"
    for gap in (b"\n", b"\\n", b'" +\n "', b"\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,00FF\n\n"):
        wasm.write_bytes(head + gap + b"MIIE" * 16)
        assert [hit.rule for hit in scan.scan_tree(tmp_path)] == ["private key"], gap
