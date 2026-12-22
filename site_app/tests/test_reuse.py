"""A build runs again only when its inputs or its output changed."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest

from repo_contract.site_app import SiteApp
from site_app import publish, reuse


@pytest.fixture
def repo(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """A git repo whose build adds one line to `runs` per run."""
    monkeypatch.setattr(reuse, "STAMPS", tmp_path / "stamps")
    monkeypatch.setattr(publish, "LIVE", tmp_path / "live")
    root = tmp_path / "repo"
    root.mkdir()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    (root / ".gitignore").write_text("dist\nruns\n")
    (root / "src.txt").write_text("one")
    return root


APP = SiteApp(
    "t", "T", "s", "tool", "mkdir -p dist && cp src.txt dist/ && echo x >> runs", "dist"
)


def runs(repo: Path) -> int:
    return len((repo / "runs").read_text().split())


def test_check_commit_publish_is_one_build(repo: Path) -> None:
    publish.build(repo, APP)
    git = ["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@t"]
    subprocess.run([*git, "add", "-A"], check=True)
    subprocess.run([*git, "commit", "-qm", "x", "--no-verify"], check=True)
    publish.build(repo, APP)
    assert runs(repo) == 1
    publish.build(repo, APP, fresh=True)
    assert runs(repo) == 2


def test_changed_source_and_changed_output_build_again(repo: Path) -> None:
    publish.build(repo, APP)
    (repo / "src.txt").write_text("two")
    assert (publish.build(repo, APP) / "src.txt").read_text() == "two"
    (repo / "dist/src.txt").write_text("spoiled")
    assert (publish.build(repo, APP) / "src.txt").read_text() == "two"
    (repo / "new.txt").write_text("untracked counts too")
    publish.build(repo, APP)
    assert runs(repo) == 4


def test_key_leaves_the_repo_alone_and_needs_git(repo: Path, tmp_path: Path) -> None:
    assert reuse.key(repo, APP)
    status = subprocess.run(
        ["git", "-C", str(repo), "status", "--short"],
        capture_output=True,
        text=True,
        check=True,
    )
    assert "?? src.txt" in status.stdout
    assert reuse.key(tmp_path, APP) == ""


def test_slots_are_shared_out(repo: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(publish, "BUILDS_AT_ONCE", 2)

    class Waited(Exception):
        pass

    def no_sleep(_: float) -> None:
        raise Waited

    monkeypatch.setattr(publish.time, "sleep", no_sleep)
    with publish.build_slot(), publish.build_slot():
        with pytest.raises(Waited), publish.build_slot():
            pass
    with publish.build_slot():
        pass
