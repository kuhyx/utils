"""An app uses only the shared parts and has no look of its own (kuhy, 2026-12-25).

"ALL EXISTING AND NEW apps use ONLY components that we just defined." The parts
are in unified-design-system/DOCS-components.md. No comment turns this off: a
part that is missing goes into design_system or web_ui first. "Fix it and make
all previous and future apps use ONLY them" (kuhy, 2026-12-30). Each app pins
SINCE or newer, the first releases that hold WCAG 2.2 level AAA.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

if __package__ in (None, ""):  # pragma: no cover - plain-script import path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from repo_contract.component_css import companions, css_looks, page_looks
from repo_contract.component_dart import dart_looks
from repo_contract.sources import read_text

# The first releases that hold WCAG 2.2 level AAA with no pill and no button in red, green or on a photo
# (kuhy, 2027-01-02).
SINCE = {"design_system": (0, 16, 0), "web_ui": (0, 17, 0)}
DOC = "utils/unified-design-system/DOCS-components.md"
SHOWN = 12
RELEASED = Path(__file__).resolve().parent.parent / "web_ui/released.json"
COPY = "ui.css"
# ui.css is these four in this order. A repo that caps the size of a file copies them.
_PIECES = ("tokens.css", "components-controls.css", "components-content.css", "components-surfaces.css")
# The files of a copy that are not ui.css; one from before SINCE is too old.
_OLD = {*_PIECES, "components.css"}
# archive: put away, nobody opens it. The others hold pages that no app shows:
# saved government pages, and pages that a model under test wrote.
_NOT_APPS = {"archive", "mkidn-granty", "omniroute-tetris-test"}
# Sites for other people that keep their own look (kuhy, 2026-12-31: do not touch them, he had the shared
# parts taken out again). design-gallery has the same list. Every other rule still reads them.
_HANDS_OFF = {"kaliszpsycholog-site", "teatr-pw"}
# Folders of tools, packages, tests and built pages; each hidden folder too.
_SKIP = re.compile(
    r"\.|dist(?:[-.]|$)|(?:node_modules|site-packages|vendor|venv|build|coverage|audit|tests?|e2e|fixtures|pdfjs|addons)$"
)
# The picture of a form that a bank made: kuhy finds the ring of the real page by it.
_COPIED_FORM = "mbank_form_mock.dart"
_SHEETS = (".css", ".scss")
_PAGES = (".astro", ".svelte", ".vue", ".html", ".tsx", ".jsx")
_FRAMEWORK = re.compile(r'"(?:astro|svelte|react|preact|vue|solid-js|@angular/core)"\s*:')
_LINKED = re.compile(r"(?<![\w-])(?:ui|components-surfaces)\.css")
_MODULE = re.compile(r"<script[^>]*\btype=[\"']module")
# The page that starts a Flutter app or a Godot game: a frame, not a screen.
_FRAME = re.compile(r"flutter(?:_bootstrap)?\.js|\$GODOT_")
_MARKUP = re.compile(r"<(script|style)\b.*?</\1>|<!--.*?-->|<[^>]*>", re.S)
# Called, or given on as a value: `run({RunApp run = runApp})`. A lock window starts with runLock of gatelock_window.
_STARTS = re.compile(r"(?<!\w)(?:runLock|runApp\w*)(?=\s*[(,;})])")


def _git(repo: Path, *words: str) -> str:
    return subprocess.run(["git", "-C", str(repo), *words], capture_output=True, text=True, check=True).stdout


def _tracked(repo: Path) -> list[Path]:
    """Each file of the repo, but not the two packages that hold the parts."""
    names = [Path(name) for name in _git(repo, "ls-files", "-z").split("\0") if name]
    return [repo / name for name in names if not {"design_system", "web_ui"} & set(name.parts) and (repo / name).is_file()]


def _is_own(name: Path) -> bool:
    """Whether the repo wrote this file for a screen. A page in docs is a text about the app."""
    folders = name.parts[:-1]
    return not any(map(_SKIP.match, folders)) and not ("docs" in folders and name.suffix in (".html", ".css"))


def _within(files: list[Path], home: Path, suffix: str | tuple[str, ...]) -> list[Path]:
    return [path for path in files if home in path.parents and path.name.endswith(suffix)]


def _pinned(manifest: Path, name: str) -> bool:
    """Whether every pin of the library is new enough; the oldest counts, an override wins over the pin."""
    found = re.findall(rf"(?m)^(?!\s*#).*{name}-v(\d+)\.(\d+)\.(\d+)", read_text(manifest))
    return bool(found) and min(tuple(map(int, version)) for version in found) >= SINCE[name]


def _since(name: str) -> str:
    return f"{name} {'.'.join(map(str, SINCE[name]))} or newer"


def _web(files: list[Path], home: Path) -> set[tuple[Path, int, str]]:
    texts = {path: read_text(path) for path in _within(files, home, _PAGES)}
    beside = frozenset(name for text in texts.values() for name in companions(text))
    found = {(path, *look) for path, text in texts.items() for look in page_looks(text, beside)}
    sheets = [path for path in _within(files, home, _SHEETS) if path.name not in (COPY, *_OLD)]
    return found | {(path, *look) for path in sheets for look in css_looks(read_text(path), beside)}


def _code(files: list[Path], app: Path) -> set[tuple[Path, int, str]]:
    return {
        (path, line, kind)
        for path in _within(files, app / "lib", ".dart")
        for line, kind in dart_looks(read_text(path))
        if not (path.name == _COPIED_FORM and "radio" in kind)
    }


def _is_release(copy: Path) -> bool:
    """Whether this ui.css, or the four files it is made of, is one release: not old, not edited."""
    names = _PIECES if copy.name in _PIECES else (copy.name,)
    whole = b"".join(path.read_bytes() for path in (copy.parent / name for name in names) if path.is_file())
    digest = hashlib.sha256(whole).hexdigest()
    released = json.loads(read_text(RELEASED)).items()
    return any(own == digest and tuple(map(int, version.split("."))) >= SINCE["web_ui"] for version, own in released)


def _off_the_parts(files: list[Path], apps: list[Path], sites: list[Path], copies: list[Path]) -> list[tuple[Path, str]]:
    """Each app, page project and page that does not take the shared parts."""
    found = [
        (app / "pubspec.yaml", f"a Flutter app pins {_since('design_system')}")
        for app in apps
        if not _pinned(app / "pubspec.yaml", "design_system")
        and any(_STARTS.search(read_text(path)) for path in _within(files, app / "lib", ".dart"))
    ]
    found += [(copy, "an old or edited copy; take utils/web_ui/dist/ui.css") for copy in copies if not _is_release(copy)]
    projects = [
        path.parent
        for path in files
        if path.name == "package.json" and _FRAMEWORK.search(read_text(path)) and _within(files, path.parent, _PAGES)
    ]
    found += [
        (home / "package.json", f"a site pins {_since('web_ui')}")
        for home in projects
        if home not in sites and not any(home in copy.parents for copy in copies)
    ]
    for page in files:
        if page.suffix != ".html" or any(home in page.parents for home in (*sites, *projects)):
            continue
        text = read_text(page)
        linked = _LINKED.search(text) or (copies and _MODULE.search(text))
        _, body, inside = text.partition("<body")
        if _MARKUP.sub("", body + inside).strip() and not linked and not _FRAME.search(text):
            found.append((page, f"a page takes the shared CSS, {_since('web_ui')}"))
    return found


def problems(repo: Path) -> list[str]:
    """One problem that lists the local looks of the repo, and one per app off the shared parts."""
    if Path(_git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip()).parent.name in _NOT_APPS | _HANDS_OFF:
        return []
    tracked = _tracked(repo)
    copies = [path for path in tracked if path.name in (COPY, *_OLD)]
    files = [path for path in tracked if _is_own(path.relative_to(repo))]
    apps = [path.parent for path in files if path.name == "pubspec.yaml"]
    sites = [path.parent for path in files if path.name == "package.json" and _pinned(path, "web_ui")]
    found = [f"{path.relative_to(repo)}: {text} ({DOC})" for path, text in _off_the_parts(files, apps, sites, copies)]
    looks = {look for app in apps for look in _code(files, app)} | _web(files, repo)
    lines = [f"{path.relative_to(repo)}:{line}: {kind}" for path, line, kind in sorted(looks)]
    if lines:
        more = [f"... and {len(lines) - SHOWN} more"] if len(lines) > SHOWN else []
        head = f"{len(lines)} looks of its own; {DOC} has the shared part:"
        found.append("\n    ".join([head, *lines[:SHOWN], *more]))
    return found


def main(argv: list[str] | None = None) -> int:
    """Check the looks alone: the night run asks this of a repo that never took the whole contract."""
    parser = argparse.ArgumentParser(description=main.__doc__)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    repo = parser.parse_args(argv).repo.resolve()
    found = problems(repo)
    for problem in found:
        print(f"repo-contract: {repo.name}: {problem}", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main())
