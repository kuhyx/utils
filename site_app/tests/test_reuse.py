"""A build runs again only when its inputs or its output changed."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path
from types import SimpleNamespace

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


def flutter(repo: Path) -> None:
    for name, text in {
        "app/pubspec.yaml": "name: t\nversion: 1.0.0\nassets: [NOTICE.md]\n",
        "app/lib/main.dart": "main",
        "app/lib/test/kept.dart": "kept",
        "app/test/a_test.dart": "a",
        "app/linux/main.cc": "c",
        "app/README.md": "r",
        "app/NOTICE.md": "n",
    }.items():
        (repo / name).parent.mkdir(parents=True, exist_ok=True)
        (repo / name).write_text(text)


@pytest.mark.parametrize(
    ("name", "text", "builds"),
    [
        ("app/pubspec.yaml", "name: t\nversion: 1.0.1\nassets: [NOTICE.md]\n", 1),
        ("app/test/a_test.dart", "b", 1),
        ("app/test/new_test.dart", "n", 1),
        ("app/linux/main.cc", "d", 1),
        ("app/README.md", "s", 1),
        ("app/pubspec.yaml", "name: t\nversion: 1.0.0\nassets: []\n", 2),
        ("app/lib/main.dart", "other", 2),
        ("app/lib/test/kept.dart", "other", 2),
        ("app/NOTICE.md", "o", 2),
        ("build.sh", "b", 2),
    ],
)
def test_flutter_builds_again_only_for_what_the_web_build_reads(
    repo: Path, name: str, text: str, builds: int
) -> None:
    flutter(repo)
    publish.build(repo, APP)
    (repo / name).write_text(text)
    publish.build(repo, APP)
    assert runs(repo) == builds


def test_a_passed_check_is_not_run_again(
    repo: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    shots, seen = tmp_path / "shots", []

    def smoke(_into: Path, app: SiteApp, into: Path) -> dict[str, dict[str, float]]:
        seen.append(app.name)
        into.mkdir(exist_ok=True)
        (into / f"{app.name}-card.webp").write_text(f"card {len(seen)}")
        if len(seen) == 1:
            raise publish.Refused("broken")
        return {"phone": {"loaded_mb": 1.0}}

    monkeypatch.setattr(publish, "smoke", smoke)
    monkeypatch.setattr(publish, "stage", lambda _dist, _app, into: into)
    monkeypatch.setattr(publish, "share", lambda _root, _into: None)
    monkeypatch.setattr(publish.one_response, "fold", lambda _root, _name: {"index.html": 1})
    check = ["--repo", str(repo), "--check", "--shots", str(shots)]
    monkeypatch.setattr(publish, "load", lambda _repo: SimpleNamespace(skip="", apps=[APP]))
    assert publish.main(check) == 1, "a refused check is no pass"
    assert publish.main(check) == 0
    assert publish.main(check) == 0
    assert len(seen) == 2, "the same build passed already"
    (shots / "t-card.webp").write_text("another agent's picture")
    publish.main(check)
    (repo / "src.txt").write_text("two")
    publish.main(check)
    publish.main([*check, "--fresh"])
    assert len(seen) == 5


def test_key_sees_a_change_in_the_second_of_the_commit(repo: Path) -> None:
    def git(*args: str) -> None:
        subprocess.run(["git", "-C", str(repo), *args], check=True)

    source = repo / "src.txt"
    git("config", "core.trustctime", "false")
    os.utime(source, (1_000_000_000, 1_000_000_000))
    git("add", "-A")
    os.utime(repo / ".git/index", (1_000_000_000, 1_000_000_000))
    before = reuse.key(repo, APP)
    with source.open("r+") as file:  # the same inode, size and time
        file.write("two")
    os.utime(source, (1_000_000_000, 1_000_000_000))
    assert reuse.key(repo, APP) != before
