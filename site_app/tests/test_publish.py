"""Staging: the sandbox goes in, private strings and broken builds stay out."""

from __future__ import annotations

import gzip
import os
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import replace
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
    assert "<head lang='x'><script src=\"/apps/demo/_sandbox.js\"></script>" in page
    assert (root / "_sandbox.js").is_file()


def test_a_page_without_an_icon_gets_the_one_of_the_site(tmp_path: Path) -> None:
    dist = site(tmp_path)
    (dist / "own.html").write_text('<head><link href="i.png" rel="shortcut icon"></head>')
    root = publish.stage(dist, app(), tmp_path / "out")
    assert f'<link rel="icon" href="{publish.SITE_ICON}">' in (root / "index.html").read_text()
    assert publish.SITE_ICON not in (root / "own.html").read_text()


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


@pytest.mark.parametrize(
    ("file", "queued"),
    [("pubspec.yaml", True), ("app/pubspec.yaml", True), ("project.godot", True), ("a/b/pubspec.yaml", False), ("x.py", False)],
)
def test_only_flutter_and_godot_builds_queue(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, file: str, *, queued: bool
) -> None:
    repo = tmp_path / "repo"
    (repo / file).parent.mkdir(parents=True)
    (repo / file).touch()
    took: list[bool] = []

    @contextmanager
    def slot() -> Iterator[None]:
        took.append(True)
        yield

    monkeypatch.setattr(publish, "build_slot", slot)
    monkeypatch.setattr(publish, "board_queues", lambda: False)
    monkeypatch.setattr(publish.reuse, "key", lambda *_: "k")
    monkeypatch.setattr(publish.reuse, "record", lambda *_: None)
    publish.build(repo, app(), fresh=True)
    assert bool(took) is queued


def test_a_build_that_waits_in_the_boards_queue_takes_no_place_of_ours(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    shims, sdk, repo = tmp_path / "shims", tmp_path / "sdk", tmp_path / "repo"
    for folder in (shims, sdk):
        folder.mkdir()
        (folder / "flutter").write_text("#!/bin/sh\n")
        (folder / "flutter").chmod(0o755)
    repo.mkdir()
    (repo / "pubspec.yaml").touch()
    monkeypatch.setattr(publish, "BOARD_SHIMS", shims)
    monkeypatch.setattr(publish.reuse, "key", lambda *_: "k")
    monkeypatch.setattr(publish.reuse, "record", lambda *_: None)
    monkeypatch.delenv("TODOIMPL_BUILD_PLACE", raising=False)
    took: list[bool] = []

    @contextmanager
    def slot() -> Iterator[None]:
        took.append(True)
        yield

    monkeypatch.setattr(publish, "build_slot", slot)
    places = tmp_path / "places"
    twice = replace(app(), build=f'echo "$TODOIMPL_BUILD_PLACE" >>{places}')

    monkeypatch.setenv("PATH", f"{shims}:{sdk}:/usr/bin:/bin")
    publish.build(repo, twice, fresh=True)
    publish.build(repo, twice, fresh=True)
    assert not took
    first, second = places.read_text().splitlines()
    assert first == second != ""  # one place in line for all builds of a run

    monkeypatch.setenv("PATH", f"{sdk}:{shims}:/usr/bin:/bin")
    publish.build(repo, twice, fresh=True)
    assert took == [True]
    assert places.read_text().splitlines()[-1] == ""


def test_the_smoke_test_of_an_app_asks_for_the_same_address_each_time(tmp_path: Path) -> None:
    first = publish.serve_same_port(tmp_path, "demo")
    port = first.server_address[1]
    try:
        assert port in publish.PORTS
        second = publish.serve_same_port(tmp_path, "demo")  # its port is taken: any free one
        assert second.server_address[1] != port
        second.shutdown()
        second.server_close()
    finally:
        first.shutdown()
        first.server_close()
    again = publish.serve_same_port(tmp_path, "demo")
    assert again.server_address[1] == port
    again.shutdown()
    again.server_close()
