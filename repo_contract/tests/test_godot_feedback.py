"""The gate: a new Godot game mounts the shared F12 feedback addon."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

import pytest

from repo_contract.godot_feedback import problems

_LOAD = 'const ADDON := "res://addons/dev_tools/dev_tools.gd"\n'


def _repo(home: Path) -> Path:
    subprocess.run(["git", "init", "-q", str(home)], check=True)
    return home


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    return _repo(tmp_path / "some-game")


def _put(repo: Path, name: str, text: str = "") -> None:
    (repo / name).parent.mkdir(parents=True, exist_ok=True)
    (repo / name).write_text(text)
    subprocess.run(["git", "-C", str(repo), "add", "-f", name], check=True)


def _commit(repo: Path, day: str) -> None:
    when = f"{day}T12:00:00"
    who = ["-c", "user.name=x", "-c", "user.email=x@example.com", "-c", "core.hooksPath=/dev/null"]
    subprocess.run(
        ["git", "-C", str(repo), *who, "commit", "-qm", "x"],
        check=True,
        env={**os.environ, "GIT_AUTHOR_DATE": when, "GIT_COMMITTER_DATE": when},
    )


@pytest.mark.parametrize("day", [None, "2027-01-02", "2028-05-05"])
def test_a_new_game_without_the_addon_is_a_problem(repo: Path, day: str | None) -> None:
    _put(repo, "game/project.godot")
    _put(repo, "other/a.gd", _LOAD)
    if day:
        _commit(repo, day)
    (found,) = problems(repo)
    assert found.startswith("game/project.godot: ")
    assert "mount.sh" in found


def test_a_game_that_loads_it_passes(repo: Path) -> None:
    _put(repo, "project.godot")
    _put(repo, "src/main.gd", _LOAD)
    assert problems(repo) == []


def test_a_game_older_than_the_rule_passes(repo: Path) -> None:
    _put(repo, "project.godot")
    _commit(repo, "2027-01-01")
    _put(repo, "a.gd")
    _commit(repo, "2027-03-01")
    assert problems(repo) == []


def test_a_reason_or_no_game_passes(repo: Path) -> None:
    _put(repo, "tests/project.godot")
    assert problems(repo) == []
    _put(repo, "project.godot")
    assert len(problems(repo)) == 1
    _put(repo, "repo-contract.toml", '[godot_feedback]\nskip = "a plugin, there is no game to look at"\n')
    assert problems(repo) == []


def test_the_package_itself_is_exempt(tmp_path: Path) -> None:
    repo = _repo(tmp_path / "godot-feedback")
    _put(repo, "project.godot")
    assert problems(repo) == []
