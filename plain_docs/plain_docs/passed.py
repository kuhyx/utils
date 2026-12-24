"""Remember which units passed, so the same line never needs the parser twice.

To load a spaCy model takes seconds, more on a small laptop, and a commit gate
has 10 s for all its hooks. Most lines of a commit were already checked when
they were written (the Claude Code hook), so the commit can skip the parser.

Only passes are kept, never failures. A key covers the unit and all that can
change its verdict: this package's code and word lists, the versions of spaCy
and its models, the repo's config, and the forced language. When one of them
changes, the old keys stop matching.
"""

from __future__ import annotations

from functools import cache
import hashlib
from importlib import resources
import os
from pathlib import Path
import time
from typing import TYPE_CHECKING

from plain_docs import glossary, model

if TYPE_CHECKING:
    from collections.abc import Iterable

    from plain_docs.extract import Unit

KEEP_DAYS = 30


def _folder() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache"
    return Path(base) / "plain-docs" / "passed"


@cache
def _tool_version() -> str:
    """Hash the code, the word lists and the parser's versions."""
    digest = hashlib.sha256()
    package = Path(str(resources.files("plain_docs")))
    for path in sorted([*package.glob("*.py"), *package.glob("data/*")]):
        digest.update(f"{path.name}\0{hashlib.sha256(path.read_bytes()).hexdigest()}\0".encode())
    for name in ("spacy", *model.MODELS.values()):
        digest.update(f"{name} {model.version(name)}\0".encode())
    return digest.hexdigest()


class Passed:
    """The units that passed under one tool version, one repo config and one language."""

    def __init__(self, path: Path, lang: str) -> None:
        """Read the passes that hold for a doc."""
        config = glossary.find_config(path.resolve())
        parts = (_tool_version(), lang, config.read_text(encoding="utf-8") if config else "")
        self.file = _folder() / hashlib.sha256("\0".join(parts).encode()).hexdigest()[:32]
        try:
            self.keys = set(self.file.read_text(encoding="ascii").split())
        except (OSError, UnicodeDecodeError):
            self.keys = set()

    @staticmethod
    def _key(unit: Unit) -> str:
        return hashlib.sha256(f"{unit.kind}\0{unit.text}".encode()).hexdigest()[:32]

    def __contains__(self, unit: Unit) -> bool:
        """Say whether this unit passed before."""
        return self._key(unit) in self.keys

    def add(self, units: Iterable[Unit]) -> None:
        """Store units that passed; a cache that cannot be written is no error."""
        new = {self._key(u) for u in units} - self.keys
        if not new:
            return
        self.keys |= new
        try:
            self.file.parent.mkdir(parents=True, exist_ok=True)
            # One short append: two runs at once cannot tear each other's lines.
            with self.file.open("a", encoding="ascii") as out:
                out.write("".join(f"{key}\n" for key in sorted(new)))
            oldest = time.time() - KEEP_DAYS * 86400
            for old in self.file.parent.iterdir():
                if old.stat().st_mtime < oldest:
                    old.unlink(missing_ok=True)
        except OSError:
            return
