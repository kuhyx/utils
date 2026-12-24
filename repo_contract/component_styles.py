"""A repo on the shared components keeps no look of its own (kuhy, 2026-12-24).

"Unify ALL components so there is exactly ONE everywhere." The check starts for
a repo when it pins design_system or web_ui at 0.6.0 or newer: the first release
that styles every control. unified-design-system/DOCS-components.md says what to
write instead. A page without a build counts from the day it holds a copy of
components-controls.css. A look that must stay (a map, a client's brand) carries
a comment `one-look: <why>` on its line or the line above; in CSS, in or above
its rule (inside an `@media` block, not above the block). A dated page in docs
(`docs/**/2026-07-19-*.html`) is a record of that day, not a screen: not read.
"""

from __future__ import annotations

import os
import re
from pathlib import Path

from repo_contract.sources import read_text

SINCE = (0, 6, 0)
DOC = "utils/unified-design-system/DOCS-components.md"
SHOWN = 12
_MARK = re.compile(r"one-look:\s*\S")
_SKIP = {"node_modules", ".venv", "venv", "build", "dist", ".dart_tool", ".git", ".astro", "coverage", "public", "audit", ".utils"}
_DART = (
    (re.compile(r"\.styleFrom\(|(?<!\w)ButtonStyle\("), "a button style"),
    (re.compile(r"(?<!\w)ElevatedButton\b|FilledButton\.tonal"), "a fourth kind of button"),
    (re.compile(r"(?<!\w)(?:Outline|Underline)InputBorder\("), "a field border"),
    (re.compile(r"(?<!\w)InkWell\("), "a homemade button (AppCard, ListTile)"),
)
_SHEETS = (".css", ".scss")
_PAGES = (".astro", ".svelte", ".vue", ".html")
_VENDORED = ("components-controls.css", "components-surfaces.css", "components.css", "tokens.css", "ui.css")
_CONTROL = re.compile(
    r"(?:^|[\s>+~])(?:(?:button|input|select|textarea|dialog|progress|table)(?![\w-])"
    r"|\.(?:btn(?:-\w+)?|icon-btn|fab|chip|card|banner|badge|pill|toast|top-bar|bottom-bar"
    r"|side-bar|list-row|segmented|tabs|menu|sheet|field)(?![\w-]))[^\s>+~]*$"
)
_LOOK = re.compile(
    r"(?:^|;)\s*(background(?:-color)?|color|border(?:-color|-radius|-style|-width)?|box-shadow"
    r"|font(?:-size|-family|-weight)?)\s*:"
)
_RULE = re.compile(r"([^{};]+)\{([^{}]*)\}")
_RECORD = re.compile(r"\d{4}-\d{2}-\d{2}-.*\.html$")
_STYLE = re.compile(r"(<style\b[^>]*>)(.*?)</style>", re.S)


def _version(text: str, name: str) -> tuple[int, ...] | None:
    found = re.search(rf"{name}-v(\d+)\.(\d+)\.(\d+)", text)
    return tuple(int(part) for part in found.groups()) if found else None


def _files(root: Path, suffix: str | tuple[str, ...]) -> list[Path]:
    found = []
    for folder, below, names in os.walk(root):
        below[:] = [name for name in below if name not in _SKIP]
        found += [Path(folder, name) for name in names if name.endswith(suffix)]
    return sorted(found)


def dart_looks(text: str) -> list[tuple[int, str]]:
    """Line and kind of each local look in one Dart file."""
    lines = text.splitlines()
    found = []
    for number, line in enumerate(lines, 1):
        above = lines[number - 2] if number > 1 else ""
        if line.lstrip().startswith("//") or _MARK.search(line) or _MARK.search(above):
            continue
        found += [(number, kind) for pattern, kind in _DART if pattern.search(line)]
    return found


def css_looks(text: str) -> list[tuple[int, str]]:
    """Line and selector of each rule that restyles a shared control."""
    # A comment keeps its length and its lines, so offsets still give the line.
    marks = [m.start() for m in re.finditer(r"/\*.*?\*/", text, re.S) if _MARK.search(m.group())]
    bare = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group()), text, flags=re.S)
    found = []
    for rule in _RULE.finditer(bare):
        if any(rule.start() <= mark < rule.end() for mark in marks):
            continue
        control = next((s.strip() for s in rule[1].split(",") if _CONTROL.search(s.strip())), None)
        if control and _LOOK.search(rule[2]):
            start = rule.start() + len(rule[1]) - len(rule[1].lstrip())
            found.append((bare.count("\n", 0, start) + 1, f"`{control}` restyled"))
    return found


def page_looks(text: str) -> list[tuple[int, str]]:
    """The same for the <style> blocks of a page or a component."""
    return [
        (text.count("\n", 0, block.start(2)) + line, look)
        for block in _STYLE.finditer(text)
        for line, look in css_looks(block[2])
    ]


def _is_record(path: Path, root: Path) -> bool:
    return "docs" in path.relative_to(root).parts[:-1] and bool(_RECORD.match(path.name))


def _sheets(root: Path) -> list[tuple[Path, int, str]]:
    return [
        (path, line, kind)
        for path in _files(root, _SHEETS + _PAGES)
        if path.name not in _VENDORED and not _is_record(path, root)
        for line, kind in (page_looks if path.suffix in _PAGES else css_looks)(read_text(path))
    ]


def _code(root: Path) -> list[tuple[Path, int, str]]:
    return [(path, *look) for path in _files(root, ".dart") for look in dart_looks(read_text(path))]


def _on_shared_parts(manifest: Path, name: str) -> bool:
    version = _version(read_text(manifest), name)
    return version is not None and version >= SINCE


def problems(repo: Path) -> list[str]:
    """One problem that lists the local looks of the repo, or nothing."""
    apps = [p.parent / "lib" for p in _files(repo, "pubspec.yaml") if _on_shared_parts(p, "design_system")]
    sites = [p.parent for p in _files(repo, "package.json") if _on_shared_parts(p, "web_ui")]
    if any(p.parent.parent.name != "web_ui" for p in _files(repo, "components-controls.css")):
        sites = [repo]
    looks = {look for app in apps for look in _code(app)} | {look for site in sites for look in _sheets(site)}
    found = [f"{path.relative_to(repo)}:{line}: {kind}" for path, line, kind in sorted(looks)]
    if not found:
        return []
    more = [f"... and {len(found) - SHOWN} more"] if len(found) > SHOWN else []
    head = f"{len(found)} local component looks; {DOC} has the shared part (or a comment `one-look: <why>`):"
    return ["\n    ".join([head, *found[:SHOWN], *more])]
