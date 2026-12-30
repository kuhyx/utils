"""one_word_hook: an edit that writes a long text is reported at once, old texts are not."""

from __future__ import annotations

import io
import json
import subprocess
from pathlib import Path
from types import SimpleNamespace

import pytest

from repo_contract import one_word, one_word_hook
from repo_contract.tests.conftest import write

OLD = "import 'package:flutter/material.dart';\nfinal a = Text('An old text');\n"


def _edit(path: Path, *hunks: dict) -> dict:
    return {"tool_input": {"file_path": str(path)}, "tool_response": {"structuredPatch": list(hunks)}}


def test_only_the_lines_of_the_edit_are_named(repo: Path) -> None:
    path = write(repo, "lib/a.dart", OLD + "final b = Text('Save the file');\n")
    hunk = {"newStart": 2, "lines": [" final a = Text('An old text');", "-final b = 1;", "+final b = Text('Save the file');"]}
    assert one_word_hook.report(_edit(path, hunk)) == ["lib/a.dart:3: Save the file"]
    assert one_word_hook.report(_edit(path)) == ["lib/a.dart:2: An old text", "lib/a.dart:3: Save the file"]


def test_files_the_rule_does_not_read_are_left_alone(repo: Path, tmp_path_factory: pytest.TempPathFactory) -> None:
    write(repo, "repo-contract.toml", '[one_word]\ncontent = ["lib/lessons/*"]\nreason = "he reads them"\n')
    for name in ("notes.md", "test/a_test.dart", "lib/lessons/a.dart"):
        assert one_word_hook.report(_edit(write(repo, name, OLD))) == []
    assert one_word_hook.report(_edit(repo / "gone.dart")) == []
    assert one_word_hook.report({"tool_input": None}) == []
    assert one_word_hook.report(_edit(write(tmp_path_factory.mktemp("bare"), "a.dart", OLD))) == []


def test_another_persons_repo_is_left_alone(repo: Path) -> None:
    path = write(repo, "lib/a.dart", OLD)
    subprocess.run(["git", "-C", str(repo), "remote", "add", "origin", "https://github.com/someone/app.git"], check=True)
    assert one_word_hook.report(_edit(path)) == []
    subprocess.run(["git", "-C", str(repo), "remote", "set-url", "origin", "https://github.com/kuhyx/app.git"], check=True)
    assert len(one_word_hook.report(_edit(path))) == 1


def _run(monkeypatch: pytest.MonkeyPatch, raw: bytes) -> int:
    monkeypatch.setattr("sys.stdin", SimpleNamespace(buffer=io.BytesIO(raw)))
    return one_word_hook.main()


def test_the_session_wakes_only_for_a_finding(repo: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]) -> None:
    assert _run(monkeypatch, b"no json") == 0
    assert _run(monkeypatch, b"[]") == 0
    assert capsys.readouterr().err == ""
    many = "".join(f"final a{n} = Text('Save the file');\n" for n in range(14))
    assert _run(monkeypatch, json.dumps(_edit(write(repo, "lib/a.dart", OLD + many))).encode()) == 2
    said = capsys.readouterr().err
    assert "lib/a.dart:2: An old text" in said
    assert "and 3 more" in said
    assert "at most one word" in said


def test_an_app_on_the_waiting_list_passes_the_commit_check(repo: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    write(repo, "lib/a.dart", OLD)
    subprocess.run(["git", "-C", str(repo), "remote", "add", "origin", "git@github.com:kuhyx/app.git"], check=True)
    assert len(one_word.problems(repo)) == 1
    monkeypatch.setattr(one_word, "_WAITING", frozenset({"app"}))
    assert one_word.problems(repo) == []
