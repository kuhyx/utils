"""Which repos are public, by the CI payload and by gh."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

from repo_contract.check import main
from repo_contract.visibility import ci_says_public, origin_name, public_names

from .conftest import good_repo


def ci(monkeypatch: pytest.MonkeyPatch, workspace: Path, payload: str) -> None:
    """Pretend to be a CI run on `workspace` with this event payload."""
    event = workspace.parent / f"{workspace.name}-event.json"
    event.write_text(payload, encoding="utf-8")
    monkeypatch.setenv("GITHUB_EVENT_PATH", str(event))
    monkeypatch.setenv("GITHUB_WORKSPACE", str(workspace))


@pytest.mark.parametrize(
    ("payload", "public"),
    [
        ({"repository": {"private": False}}, True),
        ({"repository": {"private": True}}, False),
        ({"schedule": "0 1 * * *"}, False),
    ],
)
def test_payload_decides(
    repo: Path, monkeypatch: pytest.MonkeyPatch, payload: dict, public: bool
) -> None:
    ci(monkeypatch, repo, json.dumps(payload))
    assert ci_says_public(repo) is public


def test_broken_payload_other_repo_and_no_ci(
    repo: Path,
    tmp_path_factory: pytest.TempPathFactory,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    ci(monkeypatch, repo, "{")
    assert not ci_says_public(repo)
    ci(monkeypatch, repo, '{"repository": {"private": false}}')
    assert not ci_says_public(tmp_path_factory.mktemp("other"))
    monkeypatch.delenv("GITHUB_EVENT_PATH")
    assert not ci_says_public(repo)


def test_gate_fails_a_public_repo_without_a_table(
    repo: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    good_repo(repo)
    monkeypatch.delenv("GITHUB_EVENT_PATH", raising=False)
    assert main(["--repo", str(repo)]) == 0
    ci(monkeypatch, repo, '{"repository": {"private": false}}')
    assert main(["--repo", str(repo)]) == 1
    assert "no [site_app] table" in capsys.readouterr().err


def test_origin_name(repo: Path) -> None:
    assert origin_name(repo) == ""
    for url in ("git@github.com:kuhyx/a-b.git", "https://github.com/kuhyx/a-b/"):
        subprocess.run(
            ["git", "-C", str(repo), "remote", "remove", "origin"], check=False
        )
        subprocess.run(
            ["git", "-C", str(repo), "remote", "add", "origin", url], check=True
        )
        assert origin_name(repo) == "a-b"


def test_public_names(monkeypatch: pytest.MonkeyPatch) -> None:
    def answer(*_: object, **__: object) -> subprocess.CompletedProcess[str]:
        return subprocess.CompletedProcess([], 0, stdout='[{"name": "todo"}]')

    monkeypatch.setattr("repo_contract.visibility.subprocess.run", answer)
    assert public_names() == {"todo"}

    def missing(*_: object, **__: object) -> None:
        raise FileNotFoundError("gh")

    monkeypatch.setattr("repo_contract.visibility.subprocess.run", missing)
    assert public_names() == frozenset()
