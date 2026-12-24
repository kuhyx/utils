"""gate_stamp check without a stamp: the pushed changes are tested instead."""

from __future__ import annotations

from pathlib import Path

import pytest
from gate_stamp_repo import CONFIG, gate, git, make_repo

RUNNER = """\
#!/bin/bash
base="${TEST_CHANGED_BASE:-HEAD}"
echo "changed: $(git diff --name-only "$base" | tr '\\n' ' ')"
[[ ! -e broken ]]
"""


@pytest.fixture
def repo(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """A repo with one pushed commit and one that is still to be pushed."""
    monkeypatch.delenv("GITHUB_ACTIONS", raising=False)
    monkeypatch.delenv("PRE_COMMIT_FROM_REF", raising=False)
    monkeypatch.delenv("PRE_COMMIT_TO_REF", raising=False)
    path = make_repo(tmp_path / "r", CONFIG)
    runner = path / "scripts" / "test_changed.sh"
    runner.parent.mkdir()
    runner.write_text(RUNNER, encoding="utf-8")
    runner.chmod(0o755)
    git(path, "add", ".")
    git(path, "commit", "-q", "-m", "runner")
    git(path, "update-ref", "refs/remotes/origin/main", "HEAD")
    git(path, "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
    return path


def _commit(repo: Path, name: str) -> None:
    (repo / name).write_text("x\n", encoding="utf-8")
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", name)


def test_the_pushed_commits_are_tested(repo: Path) -> None:
    _commit(repo, "a.txt")
    _commit(repo, "b.txt")
    res = gate(repo, "check")
    assert res.returncode == 0, res.stderr
    assert "changed: a.txt b.txt" in res.stdout


def test_a_failing_test_stops_the_push(repo: Path) -> None:
    _commit(repo, "broken")
    assert gate(repo, "check").returncode == 1


def test_the_pushed_range_of_an_old_branch_is_used(
    repo: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    _commit(repo, "a.txt")
    monkeypatch.setenv("PRE_COMMIT_FROM_REF", git(repo, "rev-parse", "HEAD"))
    _commit(repo, "b.txt")
    res = gate(repo, "check")
    assert "changed: b.txt" in res.stdout


def test_a_runner_that_takes_no_base_does_not_count(repo: Path) -> None:
    (repo / "scripts" / "test_changed.sh").write_text("exit 0\n", encoding="utf-8")
    _commit(repo, "a.txt")
    res = gate(repo, "check")
    assert res.returncode == 1
    assert "has NOT passed the local gate" in res.stderr
