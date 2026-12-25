"""The gate that keeps local component looks out of repos on the shared parts."""

from __future__ import annotations

from pathlib import Path

import pytest

from repo_contract.component_styles import SHOWN, css_looks, dart_looks, page_looks, problems


def _flutter(repo: Path, version: str, code: str) -> None:
    (repo / "app/lib").mkdir(parents=True)
    (repo / "app/pubspec.yaml").write_text(f"ref: design_system-v{version}\n")
    (repo / "app/lib/main.dart").write_text(code)


@pytest.mark.parametrize(
    "line",
    [
        "style: FilledButton.styleFrom(padding: x),",
        "final s = ButtonStyle(",
        "ElevatedButton(onPressed: f)",
        "FilledButton.tonal(onPressed: f)",
        "border: OutlineInputBorder(),",
        "child: InkWell(onTap: f)",
        "child: DropdownButton<int?>(",
        "child: DropdownButtonFormField<String>(",
        "DropdownMenu<Map<int, String>>(",
        "return DropdownMenu(",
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
    ],
)
def test_a_local_look_in_dart_is_found(line: str) -> None:
    assert [number for number, _ in dart_looks(f"a\n{line}")] == [2]
    assert dart_looks(f"// one-look: a key of the map\n{line}") == []
    assert dart_looks(f"{line} // one-look: brand") == []
    assert dart_looks(f"// {line}") == []


def test_shared_parts_in_dart_pass() -> None:
    assert dart_looks("style: AppButton.filled(tone)\nFilledButton(onPressed: f)\nAppCard(") == []
    assert dart_looks("AppMenuField<int>(items: [DropdownMenuItem<int>(value: 1), DropdownMenuItem(child: a)])") == []


@pytest.mark.parametrize(
    "code",
    [
        "Mine(dense: true)",
        "ListTile(title: Mine(dense: true, color: red))",
        "ListTile(\n  contentPadding: p,\n  trailing: Icon(a, color: red),\n)",
        "IconButton(onPressed: () {\n  f(iconSize: 1);\n})",
        "final Map<String, int> x = {a ? b : c};",
        "AppMenuField<int>(items: x)",
        "AppCard(child: Padding(padding: p))",
    ],
)
def test_an_argument_of_another_call_passes(code: str) -> None:
    assert dart_looks(code) == []


def test_an_argument_on_its_own_line_is_found_there() -> None:
    code = "ListTile(\n  onTap: () => f(a, [b]),\n  dense: true,\n)"
    assert dart_looks(code) == [(3, "`dense` of ListTile")]
    assert dart_looks(code.replace("  dense", "  // one-look: a map\n  dense")) == []


def test_a_reason_is_needed() -> None:
    assert dart_looks("InkWell( // one-look:") != []


@pytest.mark.parametrize(
    "rule",
    [
        "button { color: red }",
        ".bar input { border: 0 }",
        ".a, .chip.on:hover { background: red }",
        ".btn-primary { font-size: 1rem }",
    ],
)
def test_a_restyled_control_in_css_is_found(rule: str) -> None:
    assert len(css_looks(rule)) == 1
    assert css_looks(f"/* one-look: brand */ {rule}") == []


@pytest.mark.parametrize(
    "rule",
    [
        ".bar button { margin-left: auto; width: 9rem }",
        ".chip-row { background: red }",
        "button .icon { color: red }",
        "/* button { color: red } */",
        ".buttons { color: red }",
    ],
)
def test_placing_a_control_passes(rule: str) -> None:
    assert css_looks(rule) == []


def test_a_rule_in_a_media_block_has_its_own_reason() -> None:
    assert len(css_looks("@media (x) { .card { border-radius: 4px } }")) == 1
    assert css_looks("@media (x) { /* one-look: brand */ .card { border-radius: 4px } }") == []


def test_the_style_block_of_a_page_is_read() -> None:
    page = "<p>button { color: red }</p>\n<style lang='x'>\nbutton { color: red }\n</style>"
    assert page_looks(page) == [(3, "`button` restyled")]


def test_css_lines_count_through_comments() -> None:
    assert css_looks("/* a\nb */\n\nselect {\n  color: red;\n}") == [(4, "`select` restyled")]


@pytest.mark.parametrize(("version", "count"), [("0.5.3", 0), ("0.6.0", 1), ("0.10.0", 1)])
def test_starts_at_the_first_version_that_styles_all(tmp_path: Path, version: str, count: int) -> None:
    _flutter(tmp_path, version, "InkWell(")
    found = problems(tmp_path)
    assert len(found) == count
    assert all("app/lib/main.dart:1" in problem for problem in found)


def test_a_repo_without_the_shared_parts_passes(tmp_path: Path) -> None:
    (tmp_path / "package.json").write_text("{}")
    (tmp_path / "a.css").write_text("button { color: red }")
    assert problems(tmp_path) == []


def test_web_skips_packages_and_the_vendored_library(tmp_path: Path) -> None:
    (tmp_path / "package.json").write_text('"github:kuhyx/utils#web_ui-v0.6.1&path:/web_ui"')
    (tmp_path / "node_modules").mkdir()
    (tmp_path / "audit").mkdir()
    (tmp_path / ".utils").mkdir()
    for folder in (".venv/site-packages", ".backup/src", "php/vendor/a", "dist-admin", "dist.new", "ci/lib/site-packages"):
        (tmp_path / folder).mkdir(parents=True)
    for name in ("node_modules/a.css", "audit/saved-page.css", ".utils/doc.css", ".venv/site-packages/a.css", ".backup/src/a.css", "php/vendor/a/a.css", "dist-admin/a.css", "dist.new/a.css", "ci/lib/site-packages/a.css", "tokens.css", "components-controls.css"):
        (tmp_path / name).write_text("button { color: red }")
    assert problems(tmp_path) == []
    (tmp_path / "distance.css").write_text("button { color: red }\n" * (SHOWN + 2))
    (found,) = problems(tmp_path)
    assert found.startswith(f"{SHOWN + 2} local component looks")
    assert "... and 2 more" in found


def test_a_page_with_a_copy_of_the_library_counts(tmp_path: Path) -> None:
    page = "<style>button { color: red }</style>"
    for name in ("web_ui/src", "site"):
        (tmp_path / name).mkdir(parents=True)
    (tmp_path / "site/index.html").write_text(page)
    (tmp_path / "web_ui/src/components-controls.css").write_text("")
    assert problems(tmp_path) == []
    (tmp_path / "site/components-controls.css").write_text("")
    assert "site/index.html:1" in problems(tmp_path)[0]


def test_a_dated_page_in_docs_is_a_record(tmp_path: Path) -> None:
    page = "<style>button { color: red }</style>"
    (tmp_path / "docs/explanations").mkdir(parents=True)
    (tmp_path / "components-controls.css").write_text("")
    (tmp_path / "docs/explanations/2026-07-19-explanation-icons.html").write_text(page)
    assert problems(tmp_path) == []
    for name in ("docs/explanations/index.html", "docs/2026-07-19-notes.css", "2026-07-19-screen.html"):
        (tmp_path / name).write_text(page if name.endswith("html") else "button { color: red }")
    (found,) = problems(tmp_path)
    assert found.startswith("3 local component looks")
