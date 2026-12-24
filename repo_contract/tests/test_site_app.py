"""The [site_app] table: what passes, what fails, and why."""

from __future__ import annotations

from pathlib import Path

import pytest

from repo_contract.site_app import Android, ConfigError, load, problems
from repo_contract.tests.conftest import write

APP = """[site_app]
name = "todo"
title = "Todo"
summary = "Notes."
kind = "tool"
build = "scripts/build_site_app.sh --x"
dist = "build/site"
"""


def test_no_table_is_a_violation(repo: Path) -> None:
    assert "no [site_app] table" in problems(repo, public=True)[0]
    write(repo, "repo-contract.toml", "[agent_ready]\nskip = 'x'\n")
    assert "no [site_app] table" in problems(repo, public=True)[0]


def test_only_a_public_repo_owes_a_table(repo: Path) -> None:
    assert problems(repo, public=False) == []
    write(repo, "repo-contract.toml", '[site_app]\nskip = "x"\n')
    assert "real reason" in problems(repo, public=False)[0]


def test_good_table_needs_its_script(repo: Path) -> None:
    write(repo, "repo-contract.toml", APP)
    assert "does not exist" in problems(repo, public=True)[0]
    write(repo, "scripts/build_site_app.sh")
    assert problems(repo, public=True) == []


def test_skip_needs_a_reason(repo: Path) -> None:
    write(
        repo, "repo-contract.toml", "[site_app]\nskip = 'a library, nothing to open'\n"
    )
    assert problems(repo, public=True) == []
    write(repo, "repo-contract.toml", "[site_app]\nskip = 'no'\n")
    assert "real reason" in problems(repo, public=True)[0]


def test_an_android_table_names_the_launcher_and_the_icons(repo: Path) -> None:
    write(repo, "repo-contract.toml", APP)
    config = load(repo)
    assert config is not None
    assert config.apps[0].android is None
    write(repo, "repo-contract.toml", APP + 'phone_only = true\n[site_app.android]\nlabel = "Todo"\n')
    config = load(repo)
    assert config is not None
    assert config.apps[0].android == Android("Todo", "assets/icon")
    assert config.apps[0].phone_only


def test_two_apps_need_two_names(repo: Path) -> None:
    table = APP.replace("[site_app]", "[[site_app]]")
    write(repo, "repo-contract.toml", table + table)
    assert "share one name" in problems(repo, public=True)[0]
    write(repo, "repo-contract.toml", table + table.replace('"todo"', '"todo-two"'))
    config = load(repo)
    assert config is not None
    assert [app.name for app in config.apps] == ["todo", "todo-two"]


@pytest.mark.parametrize(
    ("old", "new", "why"),
    [
        ('"todo"', '"To Do"', "slug"),
        ('"todo"', '"catalog"', "slug"),
        ('"tool"', '"toy"', "kind"),
        ('"build/site"', '"../x"', "inside the repo"),
        ('"Notes."', '"<FILL IN>"', "FILL IN"),
        ('title = "Todo"\n', "", "title"),
        ('kind = "tool"', 'kind = "tool"\nport = "1"', "unknown"),
        ('kind = "tool"', 'kind = "tool"\nallow = "x"', "allow"),
        ('kind = "tool"', 'kind = "tool"\nskip = "a library, really"', "stands alone"),
        ("[site_app]", "[site_app", "unreadable"),
        ('kind = "tool"', 'kind = "tool"\nphone_only = true', "needs the android table"),
        ('kind = "tool"', 'kind = "tool"\nandroid = "Todo"', "android must be a table"),
        ('kind = "tool"', 'kind = "tool"\nandroid = {label = "todo app"}', "android label"),
        ('kind = "tool"', 'kind = "tool"\nandroid = {label = "Todo", icon = "/x"}', "inside the repo"),
    ],
)
def test_bad_tables(repo: Path, old: str, new: str, why: str) -> None:
    write(repo, "repo-contract.toml", APP.replace(old, new, 1))
    with pytest.raises(ConfigError, match=why):
        load(repo)
