"""The gate: an app uses only the shared parts and has no look of its own."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

from repo_contract import component_styles
from repo_contract.component_styles import RELEASED, SHOWN, main, problems

UTILS = Path(__file__).resolve().parents[2]
NEW = '"github:kuhyx/utils#web_ui-v0.15.0&path:/web_ui"'


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    home = tmp_path / "some-app"
    subprocess.run(["git", "init", "-q", str(home)], check=True)
    return home


def _put(repo: Path, name: str, text: str) -> None:
    (repo / name).parent.mkdir(parents=True, exist_ok=True)
    (repo / name).write_text(text)
    subprocess.run(["git", "-C", str(repo), "add", "-f", name], check=True)


def _flutter(repo: Path, version: str, code: str) -> None:
    _put(repo, "app/pubspec.yaml", f"ref: design_system-v{version}\n")
    _put(repo, "app/lib/main.dart", code)


def _copy_css(repo: Path, folder: str) -> None:
    _put(repo, f"{folder}/ui.css", (UTILS / "web_ui/dist/ui.css").read_text())


@pytest.mark.parametrize("version", ["0.6.8", "0.14.0", "1.0.0"])
def test_a_look_is_found_whatever_the_app_pins(repo: Path, version: str) -> None:
    _flutter(repo, version, "InkWell(")
    (found,) = problems(repo)
    assert "app/lib/main.dart:1" in found


def test_a_look_is_found_in_a_sheet_whatever_the_site_pins(repo: Path) -> None:
    _put(repo, "a.css", "button { color: red }")
    for manifest in ("{}", NEW.replace("0.15.0", "0.14.9"), NEW):
        _put(repo, "package.json", manifest)
        assert "a.css:1" in problems(repo)[0]


def test_only_the_repos_own_files_are_read(repo: Path) -> None:
    _put(repo, "package.json", NEW)
    for folder in (
        "node_modules",
        "audit",
        ".utils",
        "ci/lib/site-packages",
        "php/vendor/a",
        "dist-admin",
        "dist.new",
        "tests",
        "docs",
    ):
        _put(repo, f"{folder}/a.css", "button { color: red }")
    _put(repo, "docs/2026-07-19-notes.html", "<style>button { color: red }</style>")
    _put(repo, "gone.css", "button { color: red }")
    (repo / "gone.css").unlink()
    (repo / "untracked.css").write_text("button { color: red }")
    assert problems(repo) == []
    _put(repo, "distance.css", "button { color: red }\n" * (SHOWN + 2))
    (found,) = problems(repo)
    assert found.startswith(f"{SHOWN + 2} looks of its own")
    assert "... and 2 more" in found


@pytest.mark.parametrize(
    ("name", "checked"),
    [("archive", False), ("kaliszpsycholog-site", False), ("teatr-pw", False), ("teatr-pw-pytania", True)],
)
def test_only_the_named_repos_are_left_alone(tmp_path: Path, name: str, *, checked: bool) -> None:
    home = tmp_path / name
    subprocess.run(["git", "init", "-q", str(home)], check=True)
    _flutter(home, "0.1.0", "runApp(InkWell(")
    assert bool(problems(home)) is checked


def test_only_the_copy_of_a_bank_form_may_draw_a_ring(repo: Path) -> None:
    ring = "Icon(on ? Icons.radio_button_checked : Icons.radio_button_off)"
    _flutter(repo, "0.14.0", "")
    _put(repo, "app/lib/ui/mbank_form_mock.dart", ring)
    assert problems(repo) == []
    _put(repo, "app/lib/ui/mbank_form_mock.dart", "InkWell(")
    assert "mbank_form_mock.dart:1: InkWell" in problems(repo)[0]
    _flutter(repo, "0.14.0", ring)
    assert "app/lib/main.dart:1: a homemade radio" in problems(repo)[0]


def test_every_app_pins_the_shared_parts(repo: Path) -> None:
    _flutter(repo, "0.6.8", "void main() => runApp(const App());")
    assert problems(repo) == [
        f"app/pubspec.yaml: a Flutter app pins design_system 0.14.0 or newer ({component_styles.DOC})"
    ]
    _flutter(repo, "0.14.0", "void main() => runApp(const App());")
    assert problems(repo) == []
    _flutter(repo, "0.6.8", "/// `runApp` needs an engine.\nFuture<void> start({RunApp run = runApp}) async => run(app);")
    assert "pins design_system" in problems(repo)[0]
    # An older override wins over the newer pin above it; an older name in a comment pins nothing.
    pins = "ref: design_system-v0.14.0\n  # Pinned by design_system-v0.5.1\n"
    _put(repo, "app/pubspec.yaml", pins)
    assert problems(repo) == []
    _put(repo, "app/pubspec.yaml", pins + "dependency_overrides:\n  ref: design_system-v0.13.9\n")
    assert "design_system 0.14.0" in problems(repo)[0]
    # A package draws no app, so it owes no pin; it may not draw a look either.
    _flutter(repo, "0.6.8", "class A {}")
    assert problems(repo) == []
    _flutter(repo, "0.6.8", "InkWell(")
    assert "app/lib/main.dart:1" in problems(repo)[0]


def test_every_site_takes_the_shared_css(repo: Path) -> None:
    _put(repo, "web/package.json", '{"dependencies": {"astro": "7"}}')
    assert problems(repo) == []
    _put(repo, "web/src/index.astro", "<p>a</p>")
    assert ["web/package.json" in problem for problem in problems(repo)] == [True]
    _copy_css(repo, "web/src/styles")
    assert problems(repo) == []
    _put(repo, "web/src/styles/ui.css", ".tap { color: red }")
    assert "web/src/styles/ui.css: an old or edited copy" in problems(repo)[0]


def test_a_copy_of_a_release_under_the_minimum_is_old(repo: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    _copy_css(repo, "web/src/styles")
    assert problems(repo) == []
    monkeypatch.setitem(component_styles.SINCE, "web_ui", (99, 0, 0))
    assert "web/src/styles/ui.css: an old or edited copy" in problems(repo)[0]


def test_an_old_copy_is_found_in_a_vendor_folder_too(repo: Path) -> None:
    _put(repo, "web/vendor/web-ui/components-controls.css", ".tap { color: red }")
    (found,) = problems(repo)
    assert found.startswith(
        "web/vendor/web-ui/components-controls.css: an old or edited copy"
    )


def test_the_four_files_of_the_css_are_a_copy_too(repo: Path) -> None:
    names = (
        "tokens.css",
        "components-controls.css",
        "components-content.css",
        "components-surfaces.css",
    )
    for name in names:
        _put(repo, f"public/{name}", (UTILS / "web_ui/src" / name).read_text())
    _put(repo, "package.json", '{"dependencies": {"astro": "7"}}')
    _put(repo, "src/index.astro", "<p>a</p>")
    _put(
        repo,
        "page.html",
        '<link href="/components-surfaces.css"><body><p>Hello</p></body>',
    )
    assert problems(repo) == []
    _put(repo, "public/components-content.css", ".tap { color: red }")
    assert [problem.split(":")[0] for problem in problems(repo)] == sorted(
        f"public/{name}" for name in names
    )
    (repo / "public/components-content.css").unlink()
    assert len(problems(repo)) == len(names) - 1


def test_every_page_takes_the_shared_css(repo: Path) -> None:
    _put(repo, "a/index.html", "<body><p>Hello</p></body>")
    assert "a/index.html: a page takes" in problems(repo)[0]
    _put(repo, "a/index.html", '<link href="ui.css"><body><p>Hello</p></body>')
    assert problems(repo) == []
    _put(
        repo,
        "a/index.html",
        '<body><p>Hello</p><script type="module" src="m.ts"></script></body>',
    )
    assert len(problems(repo)) == 1
    _copy_css(repo, "src")
    assert problems(repo) == []


@pytest.mark.parametrize(
    "page",
    [
        "<title>a</title>",
        "<body class='x'><iframe title='game'></iframe><script>run()</script></body>",
        '<body>Loading<script src="flutter_bootstrap.js"></script></body>',
        '<body>Loading<script src="$GODOT_URL"></script></body>',
    ],
)
def test_a_page_that_only_frames_an_app_passes(repo: Path, page: str) -> None:
    _put(repo, "index.html", page)
    assert problems(repo) == []


def test_the_release_list_has_the_css_of_this_version() -> None:
    version = json.loads((UTILS / "web_ui/package.json").read_text())["version"]
    assert version in json.loads(RELEASED.read_text())
    assert component_styles._is_release(UTILS / "web_ui/dist/ui.css"), (
        "run `pnpm run build` in web_ui"
    )


def test_the_check_runs_alone(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    _flutter(repo, "0.14.0", "AppCard(child: x)")
    assert main(["--repo", str(repo)]) == 0
    assert capsys.readouterr() == ("", "")
    _flutter(repo, "0.14.0", "Card(child: x)")
    assert main(["--repo", str(repo)]) == 1
    assert "repo-contract: some-app: 1 looks of its own" in capsys.readouterr().err
