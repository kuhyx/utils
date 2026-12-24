"""Fold a page's styles and scripts into its HTML, so the first answer draws it.

A server may send about 14 KB before it must wait for the browser. A page that
fits, with all it needs to draw, is there after one round trip. `fold` takes
the sandbox first, then styles, scripts that block, modules and pictures, and
stops where the packed page would pass BUDGET: what is left stays a link. The
files stay where they are, for workers and for the other pages.
"""

from __future__ import annotations

import re
import subprocess
import tempfile
from collections.abc import Callable, Iterator
from pathlib import Path
from urllib.parse import quote

BUDGET = 13_500  # the first flight is 14,480 bytes, and the headers want some of it
SHIM = "_sandbox.js"
BASE = re.compile(r"<base\b[^>]*\bhref=[\"']?([^\"'\s>]+)", re.IGNORECASE)
SHEET = re.compile(r"<link\b(?=[^>]*\brel=[\"']?stylesheet\b)[^>]*>", re.IGNORECASE)
SCRIPT = re.compile(r"<script\b(?=[^>]*\ssrc=)[^>]*>\s*</script>", re.IGNORECASE)
INLINE = re.compile(r"<script(?![^>]*\ssrc=)(?![^>]*\stype=[\"']?(?!text/javascript))[^>]*>", re.IGNORECASE)
PICTURE = re.compile(r"<img\b[^>]*\ssrc=[\"'][^\"']+\.svg[\"'][^>]*>", re.IGNORECASE)
MODULE = re.compile(r"\stype=[\"']?module\b", re.IGNORECASE)
LATE = re.compile(r"\s(?:async|defer)\b", re.IGNORECASE)
LINK = re.compile(r"\s(?:src|href)=[\"']?([^\"'\s>]+)[\"']?", re.IGNORECASE)
MEDIA = re.compile(r"\smedia=(?:\"[^\"]*\"|'[^']*'|[^\s>]+)", re.IGNORECASE)
BODY_END = re.compile(r"</body\s*>", re.IGNORECASE)
OWN_PLACE = re.compile(r"url\((?!\s*[\"']?(?:data:|/|#))|@import", re.IGNORECASE)
COMMENT_LINE = re.compile(r"^\s*//.*\n", re.MULTILINE)


def packed(text: str) -> int:
    """The bytes the page takes on the wire."""
    done = subprocess.run(["brotli", "-q", "11", "-c"], input=text.encode(), capture_output=True, check=True)
    return len(done.stdout)


def fold(root: Path, name: str) -> dict[str, int]:
    """Fold every page under `root`, served at /apps/<name>/; the packed size of each."""
    return {str(page.relative_to(root)): _fold_page(page, root, name) for page in sorted(root.rglob("*.html"))}


def _fold_page(page: Path, root: Path, name: str) -> int:
    text = page.read_text(encoding="utf-8")
    size = packed(text)
    for change in _changes(page, root, name):
        new = change(text)
        if new != text and (new_size := packed(new)) <= BUDGET:
            text, size = new, new_size
    text = _unblock(text)
    page.write_text(text, encoding="utf-8")
    return size


def _changes(page: Path, root: Path, name: str) -> Iterator[Callable[[str], str]]:
    """Each fold on its own, the one that saves the first paint most first."""
    text = page.read_text(encoding="utf-8")
    base = BASE.search(text)
    here = _file(base.group(1), root, name, page.parent) if base else page.parent

    def swap(tag: str, body: str) -> Callable[[str], str]:
        return lambda t: t.replace(tag, body, 1)

    def find(tag: str) -> Path | None:
        link = LINK.search(tag)
        path = _file(link.group(1), root, name, here or page.parent) if link else None
        return path if path and path.is_file() else None

    scripts = [(tag, path) for tag in SCRIPT.findall(text) if (path := find(tag))]
    plain = [(tag, path) for tag, path in scripts if not MODULE.search(tag)]
    for tag, path in plain:
        if path.name == SHIM:
            code = COMMENT_LINE.sub("", path.read_text(encoding="utf-8"))
            yield swap(tag, f"<script>{_safe(code)}//# sourceURL=/apps/{name}/{SHIM}\n</script>")
    for tag in SHEET.findall(text):
        if not (path := find(tag)):
            continue
        css = path.read_text(encoding="utf-8")
        tied = OWN_PLACE.search(css)  # it names files next to itself: only good in a page that sits there too
        if not tied or path.parent == here:
            media = MEDIA.search(tag)
            css = (css if tied else _bun(path, "css") or css).replace("</style", r"<\/style")
            yield swap(tag, f"<style{media.group() if media else ''}>{css}</style>")
    for tag, path in plain:
        code = path.read_text(encoding="utf-8")
        if path.name != SHIM and "currentScript" not in code:
            body = f"<script>{_safe(code)}</script>"
            yield (lambda t, tag=tag, body=body: _last(t.replace(tag, "", 1), body)) if LATE.search(tag) else swap(tag, body)
    modules = [(tag, path) for tag, path in scripts if MODULE.search(tag)]
    if modules and len(modules) == len([t for t in SCRIPT.findall(text) if MODULE.search(t)]):
        code = _bundle([path for _, path in modules], here or page.parent)
        if code is not None:
            yield lambda t: _modules(t, [tag for tag, _ in modules], f'<script type="module">{_safe(code)}</script>')
    for tag in PICTURE.findall(text):
        if path := find(tag):
            data = "data:image/svg+xml," + quote(path.read_text(encoding="utf-8"), safe=" ='/:;,()!*@$")
            yield swap(tag, LINK.sub(lambda _, data=data: f' src="{data}"', tag, count=1))


def _file(link: str, root: Path, name: str, here: Path) -> Path | None:
    """The file of this app behind a link, or None for another place."""
    link = link.split("?")[0].split("#")[0]
    own = f"/apps/{name}/"
    if link.startswith(own):
        path = root / link.removeprefix(own)
    elif re.match(r"/|[a-z]+:", link):
        return None
    else:
        path = here / link
    return path if path.resolve().is_relative_to(root.resolve()) else None


def _last(text: str, body: str) -> str:
    """Put `body` at the end of the page, where an async or defer script would run."""
    ends = list(BODY_END.finditer(text))
    at = ends[-1].start() if ends else len(text)
    return text[:at] + body + text[at:]


def _modules(text: str, tags: list[str], body: str) -> str:
    """One module in the place of the last one: modules run in order, after the page is read."""
    for tag in tags[:-1]:
        text = text.replace(tag, "", 1)
    return text.replace(tags[-1], body, 1)


def _bundle(paths: list[Path], here: Path) -> str | None:
    """The modules and their imports as one, or None when one asks for files next to itself."""
    with tempfile.NamedTemporaryFile("w", suffix=".js", dir=here, encoding="utf-8") as entry:
        entry.write("".join(f'import "./{path.relative_to(here, walk_up=True)}";\n' for path in paths))
        entry.flush()
        code = _bun(Path(entry.name), "js")
    if code and "import.meta" in code and any(path.parent != here for path in paths):
        return None
    return code


def _bun(path: Path, kind: str) -> str | None:
    """Bun's small form of a script or a style sheet, or None when Bun cannot read it."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / f"out.{kind}"
        command = ["bun", "build", str(path), "--target", "browser", "--minify", "--outfile", str(out)]
        done = subprocess.run(command, cwd=path.parent, capture_output=True, text=True, check=False)
        if done.returncode:
            print(f"{path.name} is not folded in, bun says: {done.stderr.strip()[-300:]}")
            return None
        return out.read_text(encoding="utf-8").strip()


def _safe(code: str) -> str:
    """Code that cannot end its own <script>."""
    return re.sub(r"<(/script|!--)", r"<\\\1", code, flags=re.IGNORECASE)


def _unblock(text: str) -> str:
    """A linked script no longer holds up the drawing, unless inline code after it may need it."""
    after = max((m.start() for m in INLINE.finditer(text)), default=-1)

    def late(found: re.Match[str]) -> str:
        tag = found.group()
        if MODULE.search(tag) or LATE.search(tag) or SHIM in tag or found.start() < after:
            return tag
        return tag.replace("<script", "<script defer", 1)

    return SCRIPT.sub(late, text)
