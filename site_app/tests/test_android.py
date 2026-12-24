"""The Android app: what goes into the APK, and when a new one goes on the shelf."""

from __future__ import annotations

import json
from argparse import Namespace
from pathlib import Path

import pytest

from repo_contract.site_app import Android, SiteApp
from site_app import android, publish

LOCK = {
    "packages": {
        "numpy": {"file_name": "numpy.whl", "depends": []},
        "pandas": {"file_name": "pandas.whl", "depends": ["numpy", "pytz"]},
        "pytz": {"file_name": "pytz.whl", "depends": []},
        "scipy": {"file_name": "scipy.whl", "depends": ["numpy"]},
    }
}


def app(**extra: object) -> SiteApp:
    given = {"android": Android("Demo"), **extra}
    return SiteApp("my-demo", "Demo", "A demo.", "tool", "true", "dist", **given)  # type: ignore[arg-type]


@pytest.fixture
def shared(tmp_path: Path) -> Path:
    home = tmp_path / "shared/pyodide"
    home.mkdir(parents=True)
    names = ["pyodide.mjs", "pyodide.asm.wasm", "pyodide.asm.wasm.br", "python_stdlib.zip"]
    for name in [*names, *(entry["file_name"] for entry in LOCK["packages"].values())]:
        (home / name).write_text(name)
    (home / "pyodide-lock.json").write_text(json.dumps(LOCK))
    return tmp_path / "shared"


def staged(tmp_path: Path, script: str = "ok") -> Path:
    dist = tmp_path / "dist"
    (dist / "_astro").mkdir(parents=True)
    (dist / "index.html").write_text("<html><head><title>t</title></head></html>")
    (dist / "_astro/app.js").write_text(script)
    return publish.stage(dist, app(), tmp_path / "out")


def test_the_package_name_has_no_hyphen() -> None:
    assert android.package(app()) == "com.kuhy.my_demo"


def test_the_bridge_comes_after_the_sandbox_and_before_the_page(tmp_path: Path, shared: Path) -> None:
    android.lay_out(staged(tmp_path), app(), shared, tmp_path / "assets")
    page = (tmp_path / "assets/site/my-demo/index.html").read_text()
    assert page.index("_sandbox.js") < page.index("_android.js") < page.index("<title>")
    assert (tmp_path / "assets/site/my-demo/_android.js").is_file()
    assert (tmp_path / "assets/policy.txt").read_text() == android.CSP
    assert not (tmp_path / "assets/site/shared").exists()


def test_a_copied_link_leads_to_the_live_site() -> None:
    bridge = (Path(android.__file__).parent / "android/bridge.js").read_text(encoding="utf-8")
    assert f'const LIVE = "{publish.URL.removesuffix("/apps")}";' in bridge


def test_a_page_without_the_sandbox_is_refused(tmp_path: Path, shared: Path) -> None:
    root = staged(tmp_path)
    (root / "more.html").write_text("<head></head>")
    with pytest.raises(android.Failed, match=r"more\.html"):
        android.lay_out(root, app(), shared, tmp_path / "assets")


def test_a_python_app_brings_the_packages_it_loads_and_no_others(tmp_path: Path, shared: Path) -> None:
    script = 'loadPyodide({indexURL:"/apps/shared/pyodide/"}); await py.loadPackage(["pandas"])'
    android.lay_out(staged(tmp_path, script), app(), shared, tmp_path / "assets")
    names = {path.name for path in (tmp_path / "assets/site/shared/pyodide").iterdir()}
    core = {"pyodide.mjs", "pyodide.asm.wasm", "python_stdlib.zip", "pyodide-lock.json"}
    assert names == core | {"pandas.whl", "numpy.whl", "pytz.whl"}


def test_an_unknown_python_package_is_named(tmp_path: Path, shared: Path) -> None:
    root = staged(tmp_path, '"/apps/shared/pyodide/"; py.loadPackage("left-pad")')
    with pytest.raises(android.Failed, match="left-pad"):
        android.python_files(root, shared)


def test_a_missing_icon_says_who_draws_it(tmp_path: Path) -> None:
    with pytest.raises(android.Failed, match="app_icons"):
        android.resources(tmp_path, app(), tmp_path)


def test_the_activity_is_compiled_once_and_again_when_a_source_changes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "template/java/Main.java"
    source.parent.mkdir(parents=True)
    source.write_text("one")
    (tmp_path / "android.jar").write_text("sdk")
    (tmp_path / "out").mkdir()
    compiled: list[str] = []

    def tool(name: str, *args: object, **_: object) -> str:
        if name == "java":
            compiled.append(source.read_text())
            (Path(str(args[args.index("--output") + 1])) / "classes.dex").write_text(source.read_text())
        return ""

    monkeypatch.setattr(android, "TEMPLATE", tmp_path / "template")
    monkeypatch.setattr(android, "PLATFORM", tmp_path / "android.jar")
    monkeypatch.setattr(android, "OUT", tmp_path / "out")
    monkeypatch.setattr(android, "dexer", lambda: tmp_path / "d8.jar")
    monkeypatch.setattr(android, "run", tool)

    def code(name: str) -> str:
        (tmp_path / name).mkdir()
        return android.compile_code(tmp_path / name).read_text()

    assert [code("first"), code("second")] == ["one", "one"]
    source.write_text("two")
    assert code("third") == "two"
    assert compiled == ["one", "two"]


def test_only_a_changed_app_becomes_a_release(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    root, calls = staged(tmp_path), []
    plan = {
        "version_code": 7,
        "version_name": "1.0.7",
        "release_name": "Dunnottar",
        "repo": "kuhyx/demo",
        "commit": "abc",
        "notes": "First.",
    }

    def store(*args: object) -> str:
        calls.append(args[1])
        return json.dumps(plan)

    monkeypatch.setattr(android, "OUT", tmp_path)
    monkeypatch.setattr(android, "run", store)
    monkeypatch.setattr(android, "pack", lambda *_, **given: calls.append(given) or tmp_path / "x.apk")
    assert "Dunnottar" in android.shelve(tmp_path, app(), root)
    assert calls == ["next", {"code": 7, "version": "1.0.7"}, "add"]
    assert "nothing changed" in android.shelve(tmp_path, app(), root)
    (root / "_astro/app.js").write_text("new")
    android.shelve(tmp_path, app(), root)
    assert calls.count("add") == 2


@pytest.mark.parametrize(
    ("extra", "check", "live", "packed", "shelved"),
    [
        ({}, False, True, False, True),
        ({}, True, False, True, False),
        ({"phone_only": True}, False, False, False, True),
        ({"android": None}, False, True, False, False),
    ],
)
def test_what_a_publish_run_does(  # noqa: PLR0913 - the table above
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    extra: dict[str, object],
    *,
    check: bool,
    live: bool,
    packed: bool,
    shelved: bool,
) -> None:
    did: list[str] = []
    dist = tmp_path / "dist"
    dist.mkdir()
    (dist / "index.html").write_text("<head></head>")
    (tmp_path / "my-demo-card.webp").touch()
    monkeypatch.setattr(publish, "share", lambda *_: None)
    monkeypatch.setattr(publish, "smoke", lambda *_: {"phone": {"loaded_mb": 1}})
    monkeypatch.setattr(publish.reuse, "record_pass", lambda *_: None)
    monkeypatch.setattr(publish, "swap", lambda *_: did.append("live"))
    monkeypatch.setattr(publish, "verify_live", lambda *_: None)
    monkeypatch.setattr(android, "pack", lambda *_, **__: did.append("packed"))
    monkeypatch.setattr(android, "shelve", lambda *_: did.append("shelved"))
    args = Namespace(no_build=True, fresh=True, check=check, debug_apk=False, shots=tmp_path)
    publish.run(tmp_path, app(**extra), args)
    assert set(did) == {name for name, on in (("live", live), ("packed", packed), ("shelved", shelved)) if on}


def test_a_store_failure_does_not_hold_the_site_back(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    did: list[str] = []

    def broken(*_: object) -> str:
        raise android.Failed("the shelf is full")

    dist = tmp_path / "dist"
    dist.mkdir()
    (dist / "index.html").write_text("<head></head>")
    (tmp_path / "my-demo-card.webp").touch()
    monkeypatch.setattr(publish, "share", lambda *_: None)
    monkeypatch.setattr(publish, "smoke", lambda *_: {"phone": {"loaded_mb": 1}})
    monkeypatch.setattr(publish.reuse, "record_pass", lambda *_: None)
    monkeypatch.setattr(publish, "swap", lambda *_: did.append("live"))
    monkeypatch.setattr(publish, "verify_live", lambda *_: None)
    monkeypatch.setattr(android, "shelve", broken)
    args = Namespace(no_build=True, fresh=True, check=False, debug_apk=False, shots=tmp_path)
    with pytest.raises(android.Failed, match="shelf is full"):
        publish.run(tmp_path, app(), args)
    assert did == ["live"]
