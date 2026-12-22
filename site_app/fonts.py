"""Host the fonts the Flutter engine would ask fonts.gstatic.com for.

A Flutter web build names Roboto and some 700 Noto pieces (emoji, CJK, symbols)
by path and loads one when a glyph needs it. The policy blocks that host, so
`mirror` copies every path a build names to `/apps/shared/fonts/` once, for all
apps, and `sandbox.js` sends the engine's requests there.
"""

from __future__ import annotations

import re
import urllib.request
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SOURCE = "https://fonts.gstatic.com/s/"
BUNDLES = ("main.dart.js", "main.dart.wasm")
FONT = re.compile(rb"[a-z0-9]+/v\d+/[A-Za-z0-9_.-]+\.(?:woff2|ttf|otf)")
THREADS = 16


def named(root: Path) -> set[str]:
    """The font paths the Flutter bundles under `root` can ask for."""
    found: set[str] = set()
    for name in BUNDLES:
        for path in root.rglob(name):
            found.update(match.decode() for match in FONT.findall(path.read_bytes()))
    return found


def fetch(path: str) -> bytes:  # pragma: no cover - network
    """One font from Google's static host."""
    with urllib.request.urlopen(SOURCE + path, timeout=60) as reply:  # noqa: S310 - fixed https host
        return reply.read()


def mirror(root: Path, into: Path, get: Callable[[str], bytes] = fetch) -> int:
    """Download what `root` names and `into` lacks; return how many were new."""
    missing = sorted(path for path in named(root) if not (into / path).is_file())

    def save(path: str) -> None:
        target = into / path
        target.parent.mkdir(parents=True, exist_ok=True)
        fresh = target.with_name(f".{target.name}.part")
        fresh.write_bytes(get(path))
        fresh.replace(target)

    with ThreadPoolExecutor(THREADS) as pool:
        list(pool.map(save, missing))
    return len(missing)
