"""The WCAG 2.2 AAA rule: what a text shows, and who measures the rest."""

from __future__ import annotations

import subprocess
from typing import TYPE_CHECKING

import pytest

from repo_contract.wcag import faults, problems

if TYPE_CHECKING:
    from pathlib import Path

BAD = [
    (".html", "<html><body>"),
    (".html", '<html lang="pl">\n<img src="a.png">'),
    (".html", '<iframe src="a"></iframe>'),
    (".html", '<meta name="viewport" content="width=device-width, user-scalable=no">'),
    (".html", '<meta name="viewport" content="maximum-scale=1">'),
    (".html", '<meta http-equiv="refresh" content="30">'),
    (".tsx", "<p tabIndex={2}>"),
    (".html", "<marquee>x</marquee>"),
    (".svelte", '<input class="outline-none">'),
    (".css", "a:focus { color: red; outline: none }"),
    (".scss", "p { text-align: justify }"),
    (".dart", "Text('x', textScaler: TextScaler.noScaling)"),
    (".dart", "textAlign: TextAlign.justify"),
    (".dart", "tapTargetSize: MaterialTapTargetSize.shrinkWrap"),
    (".dart", "color: AppPalette.accent,"),
    (".dart", "Icon(Icons.call, color: AppPillTone.success.color)"),
]
GOOD = [
    (".html", '<html class="a" lang="en"><img alt="" src="a"><iframe title="Map"></iframe>'),
    (".tsx", '<img onLoad={() => go()} alt="Logo" /><img {...rest} />'),
    (".html", '<meta http-equiv="refresh" content="0; url=/pl/">'),
    (".html", '<p tabindex="0"><p tabindex="-1">'),
    (".css", "a:focus:not(:focus-visible) { outline: none }"),
    (".css", "a { outline: 0.5px solid; outline: 0.2em }"),
    (".css", "/* wcag-ok: the ring is on the row */\na { outline: none }"),
    (".dart", "// TextScaler.noScaling cuts text.\nAppPalette.onFill"),
    (".dart", "textScaler: TextScaler.noScaling, // wcag-ok: a letter in a picture"),
]


@pytest.mark.parametrize(("suffix", "text"), BAD)
def test_fault(suffix: str, text: str) -> None:
    """Each of these is one fault, on its line."""
    ((line, _),) = faults(suffix, text)
    assert line == text.count("\n") + 1


@pytest.mark.parametrize(("suffix", "text"), GOOD)
def test_right(suffix: str, text: str) -> None:
    """None of these is a fault."""
    assert faults(suffix, text) == []


def _repo(top: Path, files: dict[str, str], name: str = "app") -> Path:
    repo = top / name
    for path, text in files.items():
        (repo / path).parent.mkdir(parents=True, exist_ok=True)
        (repo / path).write_text(text)
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "add", "-A"], check=True)
    return repo


APP = {"pubspec.yaml": "name: a\n", "lib/main.dart": "void main() => runApp(x);\n"}


def test_an_app_needs_a_measured_screen(tmp_path: Path) -> None:
    """An app with no such test is named; with one it is fine; a package is not asked."""
    assert "no test calls expectWcagAaa" in problems(_repo(tmp_path, APP))[0]
    measured = {"test/a_test.dart": "await expectWcagAaa(tester);"}
    assert problems(_repo(tmp_path, APP | measured, "b")) == []
    assert problems(_repo(tmp_path, {"pubspec.yaml": "name: a\n"}, "c")) == []
    lock = {"lib/main.dart": "void main() => runLock(errors, (run) => x);\n"}
    assert "no test calls expectWcagAaa" in problems(_repo(tmp_path, APP | lock, "d"))[0]


def test_an_app_in_a_folder_at_a_commit(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """A commit from a worktree sets GIT_DIR; the tests of an app in a folder are still found."""
    app = {f"app/{name}": text for name, text in APP.items()}
    repo = _repo(tmp_path, app | {"app/test/a_test.dart": "await expectWcagAaa(tester);"})
    monkeypatch.setenv("GIT_DIR", str(repo / ".git"))
    assert problems(repo) == []


PAGE = {"index.html": '<html lang="en"><body>Hi</body></html>'}
SHIM = "scripts/check_agent_ready.sh"
WIRED = {SHIM: "", ".pre-commit-config.yaml": "- id: agent-ready\n"}


@pytest.mark.parametrize(
    ("more", "said"),
    [
        ({}, "pages that no browser checks"),
        ({"repo-contract.toml": '[wcag]\ndist = "."\n'}, "not checked at a commit"),
        ({"repo-contract.toml": '[wcag]\ndist = "."\n', **WIRED}, None),
        ({"repo-contract.toml": '[agent_ready]\ndist = "."\n', **WIRED}, None),
        ({"repo-contract.toml": '[agent_ready]\nskip = "a tool"\n'}, "pages that no browser checks"),
        ({"repo-contract.toml": '[wcag]\nskip = "no person opens it"\n'}, None),
        ({"repo-contract.toml": "[wcag]\nskip = true\n"}, "must say why"),
        ({"repo-contract.toml": "[wcag\n"}, None),
    ],
)
def test_pages_are_measured(tmp_path: Path, more: dict[str, str], said: str | None) -> None:
    """A repo with pages says where they are and checks them at a commit."""
    found = problems(_repo(tmp_path, PAGE | more))
    assert len(found) == (said is not None)
    assert said is None or said in found[0]


def test_a_long_list_is_cut(tmp_path: Path) -> None:
    """Twelve lines are shown; the rest is a number."""
    sheet = {"a.css": "p { text-align: justify }\n" * 14}
    (found,) = problems(_repo(tmp_path, sheet))
    assert found.startswith("14 faults")
    assert found.endswith("... and 2 more")


def test_not_his(tmp_path: Path) -> None:
    """The repos that kuhy left out by name."""
    assert problems(_repo(tmp_path, {"a.html": "<html>"}, "cleanup-plate")) == []
