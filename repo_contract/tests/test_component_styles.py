"""The gate: an app uses only the shared parts and has no look of its own."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

from repo_contract import component_styles
from repo_contract.component_css import companions, css_looks, page_looks
from repo_contract.component_dart import dart_looks
from repo_contract.component_styles import RELEASED, SHOWN, main, problems

UTILS = Path(__file__).resolve().parents[2]
NEW = '"github:kuhyx/utils#web_ui-v0.7.0&path:/web_ui"'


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


@pytest.mark.parametrize(
    "line",
    [
        "style: FilledButton.styleFrom(padding: x),",
        "final s = (on ? FilledButton.styleFrom : null)?.call();",
        "SizedBox(height: 72, child: FilledButton.icon(onPressed: f, label: x))",
        "SizedBox(width: w(1), height: 72, child: const OutlinedButton(onPressed: f))",
        "SizedBox.square(dimension: 64, child: IconButton(onPressed: f, icon: x))",
        "ConstrainedBox(constraints: const BoxConstraints(minHeight: 60), child: TextButton(onPressed: f))",
        "final s = ButtonStyle(",
        "ElevatedButton(onPressed: f)",
        "FilledButton.tonal(onPressed: f)",
        "border: OutlineInputBorder(),",
        "child: InkWell(onTap: f)",
        "child: DropdownButton<int?>(",
        "DropdownMenu<Map<int, String>>(",
        "FloatingActionButton.small(onPressed: f)",
        "decoration: const InputDecoration.collapsed(hintText: x),",
        "materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,",
        "ListTile(title: Text(a), dense: true)",
        "CheckboxListTile(value: v, onChanged: (v) { f(v); }, visualDensity: d)",
        "IconButton.filled(icon: Icon(a), iconSize: 40)",
        "ChoiceChip(label: Text(a), labelStyle: s)",
        "AppBar(toolbarHeight: 40)",
        "AppCard(color: red, child: x)",
        "LinearProgressIndicator(minHeight: 8)",
        "InputDecoration(labelText: a, isDense: true)",
        "FloatingActionButton(mini: true)",
        "Card(child: x)",
        "Chip(label: x)",
        "messenger.showSnackBar(SnackBar(content: x))",
        "Dialog.fullscreen(child: x)",
        "decoration: const BoxDecoration(color: red),",
        "borderRadius: BorderRadius.circular(8),",
        "borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),",
        "const corner = Radius.circular(8);",
        "shape: RoundedRectangleBorder(side: s),",
        "Material(color: red, child: x)",
        "GestureDetector(onTap: f, child: x)",
        "theme: ThemeData.dark(),",
        "CardTheme(data: d, child: x)",
        "import 'package:flutter/cupertino.dart';",
    ],
)
def test_a_local_look_in_dart_is_found(line: str) -> None:
    assert {number for number, _ in dart_looks(f"a\n{line}")} == {2}
    assert dart_looks(f"// {line}") == []


@pytest.mark.parametrize(
    "code",
    [
        "style: AppButton.filled(tone)\nFilledButton(onPressed: f)\nAppCard(",
        "AppMenuField<int>(items: [DropdownMenuItem<int>(value: 1), DropdownMenuItem(child: a)])",
        "Mine(dense: true)",
        "ListTile(title: Mine(dense: true, color: red))",
        "ListTile(\n  contentPadding: p,\n  trailing: Icon(a, color: red),\n)",
        "IconButton(onPressed: () {\n  f(iconSize: 1);\n})",
        "final Map<String, int> x = {a ? b : c};",
        "AppCard(child: Padding(padding: p))",
        "Material(type: MaterialType.transparency, child: x)",
        "GestureDetector(onTapUp: f, onPanUpdate: g, child: map)",
        "CustomPaint(painter: Chart())",
        "canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(2)), paint);",
        "path\n  ..moveTo(1, 2)\n  ..arcToPoint(const Offset(4, 5), radius: const Radius.circular(8));",
        "final radius = Radius.elliptical(next(), next());\npath.arcToPoint(end, radius: radius);",
        "canvas.drawRRect(ui.RRect.fromRectAndRadius(bar, const Radius.circular(2)), paint);",
        "pw.BoxDecoration(borderRadius: pw.BorderRadius.circular(4))",
        "SizedBox(width: double.infinity, child: FilledButton(onPressed: f, child: x))",
        "ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: FilledButton(onPressed: f))",
        "SizedBox(height: 8), Padding(padding: p, child: FilledButton(onPressed: f))",
        "SizedBox(height: 200, child: ListView(children: [FilledButton(onPressed: f)]))",
        "final theme = Theme.of(context);",
    ],
)
def test_a_shared_part_in_dart_passes(code: str) -> None:
    assert dart_looks(code) == []


def test_an_argument_on_its_own_line_is_found_there() -> None:
    assert dart_looks("ListTile(\n  onTap: () => f(a, [b]),\n  dense: true,\n)") == [(3, "`dense` of ListTile")]


@pytest.mark.parametrize(
    "rule",
    [
        "button { color: red }",
        ".bar input { border: 0 }",
        ".a, .chip.on:hover { background: red }",
        ".btn-primary { font-size: 1rem }",
        ".mine { border-radius: 4px; background: red }",
        ".mine { border-top-left-radius: 4px; border: 1px solid red }",
        ".mine { cursor: pointer }",
        ".mine { box-shadow: 0 1px 2px red }",
        ".row:has(.chip, .pill) .btn { color: red }",
    ],
)
def test_a_look_in_css_is_found(rule: str) -> None:
    assert len(css_looks(rule)) == 1
    assert css_looks(f"/* {rule} */") == []


@pytest.mark.parametrize(
    "rule",
    [
        ".bar button { margin-left: auto; width: 9rem }",
        ".chip-row { background: red }",
        "button .icon { color: red }",
        ".buttons { color: red }",
        ".mine { border-radius: 0; background: red }",
        ".mine { border-radius: 4px; background: none }",
        ".mine { box-shadow: none }",
    ],
)
def test_placing_a_part_passes(rule: str) -> None:
    assert css_looks(rule) == []


def test_a_comma_in_nested_brackets_does_not_split_a_selector() -> None:
    rule = ":is(.a, .b:has(.c), .mark) > .d { cursor: pointer }\n.e, .f .btn { color: red }"
    assert css_looks(rule) == [
        (1, "`:is(.a, .b:has(.c), .mark) > .d` is a homemade button (.tap, <button>)"),
        (2, "`.f .btn` restyles a shared part"),
    ]
    assert css_looks(".list:is(.a, button:has(.c)) .d { color: red }") == []


def test_css_lines_count_through_comments() -> None:
    assert css_looks("/* a\nb */\n\nselect {\n  color: red;\n}") == [(4, "`select` restyles a shared part")]


def test_a_class_beside_a_shared_part_may_not_draw() -> None:
    page = '<button class="btn save is-on">a</button><p class="text">b</p><Row className={cx("card", "wide")} />'
    assert companions(page) == {"save"}
    assert companions('<div class="card wide">') == {"wide"}
    beside = frozenset({"save"})
    assert css_looks(".save { color: red }", beside) == [(1, "`.save` restyles a shared part")]
    assert css_looks(".save { margin: 0 }", beside) == []
    assert css_looks(".save { color: red }") == []


def test_a_page_is_read_in_its_style_block_and_its_style_attributes() -> None:
    page = "<p>button { color: red }</p>\n<style lang='x'>\nbutton { color: red }\n</style>"
    assert page_looks(page) == [(3, "`button` restyles a shared part")]
    assert page_looks("<script>const a = `<style>button { color: red }</style>`</script>") == []
    assert page_looks('\n<div class="card" style="color: red">') == [(2, "style on <div> restyles a shared part")]
    assert page_looks('<div style="cursor: pointer">') == [(1, "style on <div> is a homemade button (.tap, <button>)")]
    assert page_looks('<div class="card" style="margin: 0"><p style="color: red">') == []


@pytest.mark.parametrize("version", ["0.6.8", "0.7.0", "0.10.0"])
def test_a_look_is_found_whatever_the_app_pins(repo: Path, version: str) -> None:
    _flutter(repo, version, "InkWell(")
    (found,) = problems(repo)
    assert "app/lib/main.dart:1" in found


def test_a_look_is_found_in_a_sheet_whatever_the_site_pins(repo: Path) -> None:
    _put(repo, "a.css", "button { color: red }")
    for manifest in ("{}", NEW.replace("0.7.0", "0.6.9"), NEW):
        _put(repo, "package.json", manifest)
        assert "a.css:1" in problems(repo)[0]


def test_only_the_repos_own_files_are_read(repo: Path) -> None:
    _put(repo, "package.json", NEW)
    for folder in ("node_modules", "audit", ".utils", "ci/lib/site-packages", "php/vendor/a", "dist-admin", "dist.new", "tests", "docs"):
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


def test_a_repo_without_an_app_is_left_alone(tmp_path: Path) -> None:
    home = tmp_path / "archive"
    subprocess.run(["git", "init", "-q", str(home)], check=True)
    _flutter(home, "0.1.0", "runApp(InkWell(")
    assert problems(home) == []


def test_every_app_pins_the_shared_parts(repo: Path) -> None:
    _flutter(repo, "0.6.8", "void main() => runApp(const App());")
    assert problems(repo) == [f"app/pubspec.yaml: a Flutter app pins design_system 0.7.0 or newer ({component_styles.DOC})"]
    _flutter(repo, "0.7.0", "void main() => runApp(const App());")
    assert problems(repo) == []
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


def test_an_old_copy_is_found_in_a_vendor_folder_too(repo: Path) -> None:
    _put(repo, "web/vendor/web-ui/components-controls.css", ".tap { color: red }")
    (found,) = problems(repo)
    assert found.startswith("web/vendor/web-ui/components-controls.css: an old or edited copy")


def test_the_four_files_of_the_css_are_a_copy_too(repo: Path) -> None:
    names = ("tokens.css", "components-controls.css", "components-content.css", "components-surfaces.css")
    for name in names:
        _put(repo, f"public/{name}", (UTILS / "web_ui/src" / name).read_text())
    _put(repo, "package.json", '{"dependencies": {"astro": "7"}}')
    _put(repo, "src/index.astro", "<p>a</p>")
    _put(repo, "page.html", '<link href="/components-surfaces.css"><body><p>Hello</p></body>')
    assert problems(repo) == []
    _put(repo, "public/components-content.css", ".tap { color: red }")
    assert [problem.split(":")[0] for problem in problems(repo)] == sorted(f"public/{name}" for name in names)
    (repo / "public/components-content.css").unlink()
    assert len(problems(repo)) == len(names) - 1


def test_every_page_takes_the_shared_css(repo: Path) -> None:
    _put(repo, "a/index.html", "<body><p>Hello</p></body>")
    assert "a/index.html: a page takes" in problems(repo)[0]
    _put(repo, "a/index.html", '<link href="ui.css"><body><p>Hello</p></body>')
    assert problems(repo) == []
    _put(repo, "a/index.html", '<body><p>Hello</p><script type="module" src="m.ts"></script></body>')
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
    assert component_styles._is_release(UTILS / "web_ui/dist/ui.css"), "run `pnpm run build` in web_ui"


def test_the_check_runs_alone(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    _flutter(repo, "0.7.0", "AppCard(child: x)")
    assert main(["--repo", str(repo)]) == 0
    assert capsys.readouterr() == ("", "")
    _flutter(repo, "0.7.0", "Card(child: x)")
    assert main(["--repo", str(repo)]) == 1
    assert "repo-contract: some-app: 1 looks of its own" in capsys.readouterr().err
