"""Refuse to publish a build that carries kuhy's hosts, paths, keys or mail.

The build goes to strangers. A Flutter or Godot bundle keeps every string the
compiler could not prove dead, so a sync URL behind an `if` still ships.
"""

from __future__ import annotations

import re
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path

CHUNK = 8 * 1024 * 1024
OVERLAP = 512
CONTEXT = 24
MAX_HITS = 5

RULES: tuple[tuple[str, re.Pattern[bytes]], ...] = (
    ("private subdomain", re.compile(rb"[a-z0-9-]+\.kuhy\.duckdns\.org")),
    ("private cloud host", re.compile(rb"kuhy-cloud\.duckdns\.org")),
    ("LAN address", re.compile(rb"(?<![\d.])192\.168\.\d{1,3}\.\d{1,3}(?![\d.])")),
    ("home path", re.compile(rb"/home/kuhy\b")),
    ("GitHub token", re.compile(rb"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{40,})")),
    ("Google API key", re.compile(rb"\bAIza[0-9A-Za-z_-]{35}")),
    ("Firebase database", re.compile(rb"[a-z0-9-]+\.(?:firebaseio\.com|firebasedatabase\.app)")),
    ("Anthropic or OpenAI key", re.compile(rb"\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{32,}")),
    # Godot's stock wasm holds the bare PEM headers (its TLS library), so a header counts only with a key after it.
    ("private key", re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----(?:[\s\"'+,]|\\[rn]|(?:Proc-Type|DEK-Info):[^\n\\]{1,80})*[A-Za-z0-9+/]{40}")),
    ("sync data repo", re.compile(rb"kuhyx/(?:syncs|claude-config|cv)\b")),
    ("mail address", re.compile(rb"\b[A-Za-z0-9._%+-]*(?:kuhy|rudnicki)[A-Za-z0-9._%+-]*@[a-z0-9.-]+\.[a-z]{2,}", re.I)),
)


@dataclass(frozen=True)
class Hit:
    """One forbidden string in one file."""

    rule: str
    path: str
    text: str

    def __str__(self) -> str:
        return f"{self.rule} in {self.path}: {self.text}"


def _chunks(path: Path) -> Iterator[bytes]:
    """The file in overlapping pieces, so a match across a border is found."""
    tail = b""
    with path.open("rb") as handle:
        while piece := handle.read(CHUNK):
            yield tail + piece
            tail = piece[-OVERLAP:]


def scan_file(path: Path, label: str, allow: tuple[str, ...] = ()) -> list[Hit]:
    """Distinct forbidden strings in one file, minus the allowed ones."""
    allowed = {a.encode() for a in allow}
    seen: dict[tuple[str, bytes], Hit] = {}
    for chunk in _chunks(path):
        for rule, pattern in RULES:
            for match in pattern.finditer(chunk):
                text = match.group()
                if text not in allowed:
                    seen.setdefault((rule, text), Hit(rule, label, text.decode("latin-1")))
    return list(seen.values())


def scan_tree(root: Path, allow: tuple[str, ...] = ()) -> list[Hit]:
    """Every hit under `root`; source maps and symlinks are hits themselves."""
    hits: list[Hit] = []
    for path in sorted(root.rglob("*")):
        label = str(path.relative_to(root))
        if path.is_symlink():
            hits.append(Hit("symlink", label, str(path.readlink())))
        elif path.is_file():
            if path.suffix == ".map":
                hits.append(Hit("source map", label, "drop it from the build"))
            hits.extend(scan_file(path, label, allow))
    return hits
