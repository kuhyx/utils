"""The memory of passed units."""

from __future__ import annotations

import os
from typing import TYPE_CHECKING

import pytest

from plain_docs import cli, passed, rules

if TYPE_CHECKING:
    from pathlib import Path

GOOD = "The old man sold his small boat.\n"
BAD = "The boat was sold by the old man.\n"


@pytest.fixture
def parsed(monkeypatch: pytest.MonkeyPatch) -> list[str]:
    """List each text that reaches the parser."""
    seen: list[str] = []
    real = rules.check_texts

    def spy(texts: list[str], *args: object) -> list[rules.Result]:
        seen.extend(texts)
        return real(texts, *args)  # type: ignore[arg-type]

    monkeypatch.setattr(rules, "check_texts", spy)
    return seen


def test_a_passed_line_is_not_parsed_again(tmp_path: Path, parsed: list[str]) -> None:
    doc = tmp_path / "README.md"
    doc.write_text(GOOD)
    assert cli.failures(doc) == (1, [])
    assert cli.failures(doc) == (1, [])
    assert parsed == [GOOD.strip()]


def test_a_failed_line_fails_each_time(tmp_path: Path, parsed: list[str]) -> None:
    doc = tmp_path / "README.md"
    doc.write_text(GOOD + "\n" + BAD)
    for _ in range(2):
        checked, fails = cli.failures(doc)
        assert checked == 2
        assert [f.unit.text for f in fails] == [BAD.strip()]
    assert parsed == [GOOD.strip(), BAD.strip(), BAD.strip()]


def test_a_new_repo_config_or_language_checks_again(tmp_path: Path, parsed: list[str]) -> None:
    doc = tmp_path / "README.md"
    doc.write_text(GOOD)
    cli.failures(doc)
    (tmp_path / ".plain-docs.yaml").write_text("names:\n  Tetris: The game drops blocks.\n")
    cli.failures(doc)
    cli.failures(doc, "pl")
    assert parsed == [GOOD.strip()] * 3


def test_a_new_tool_version_checks_again(tmp_path: Path, parsed: list[str], monkeypatch: pytest.MonkeyPatch) -> None:
    doc = tmp_path / "README.md"
    doc.write_text(GOOD)
    cli.failures(doc)
    monkeypatch.setattr(passed, "_tool_version", lambda: "newer")
    cli.failures(doc)
    assert parsed == [GOOD.strip()] * 2


def test_old_files_go_and_a_locked_cache_is_no_error(tmp_path: Path, own_cache: Path) -> None:
    doc = tmp_path / "README.md"
    doc.write_text(GOOD)
    folder = own_cache / "plain-docs" / "passed"
    folder.mkdir(parents=True)
    old = folder / "old"
    old.touch()
    os.utime(old, (0, 0))
    cli.failures(doc)
    assert not old.exists()
    assert len(list(folder.iterdir())) == 1
    next(folder.iterdir()).unlink()
    folder.rmdir()
    folder.touch()  # a file where the folder should be
    assert cli.failures(doc) == (1, [])
