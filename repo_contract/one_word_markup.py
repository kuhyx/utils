"""Shown texts in markup and word lists: HTML, JSX, Astro, Android XML, .arb and locale JSON (rule: one_word.py)."""

from __future__ import annotations

import json
import re
from collections.abc import Iterator

from repo_contract.one_word_code import Shown
from repo_contract.one_word_count import HOLE

_DROP = re.compile(
    r"<!--.*?-->|\{/\*.*?\*/\}|<(script|style|svg|pre|code|title|noscript)\b.*?</\1\s*>|\A---\n.*?\n---", re.DOTALL | re.IGNORECASE
)
_READER_ONLY = re.compile(r"""<(\w+)\b[^<>]*\bclass(?:Name)?=["'][^"'<>]*\b(?:sr-only|visually-hidden)\b[^<>]*>.*?</\1\s*>""", re.DOTALL)
_INLINE = re.compile(r"</?(?:b|i|em|strong|span|a|small|mark|u|br|kbd|sup|sub|wbr)\b[^<>]*>", re.IGNORECASE)
# Tabs, a status with its dot, and a name beside its live value are things of their own, not one sentence
_APART = re.compile(r"</a\s*>(?=\s*<a\b)|</span\s*>(?=\s*<span\b[^<>]*\b(?:pill|chip|badge)\b|\s*<span\b[^<>]*>\s*<i\b[^<>]*\bdot\b|\s*<span\b[^<>]*>\{[^{}]*\}[^<>\s]*</span)", re.IGNORECASE)
_TEXT = re.compile(r">([^<>]+)(?=<)")
_ATTRIBUTE = re.compile(r"""\s(?:title|placeholder|data-tip|data-tooltip|label)=(["'])(.*?)\1""", re.DOTALL)
_ANDROID = re.compile(r'\bandroid:(?:text|hint|title|summary|description|label)\s*=\s*"(?!@)([^"]+)"')
_STRING = re.compile(r'<(?:string|item)\b([^>]*)>(.*?)</(?:string|item)>', re.DOTALL)
_HOLES = re.compile(r"\$?\{[^{}]*\}|%\d*\$?[sdif@]")
_SCENE = re.compile(r'^(?:text|tooltip_text|placeholder_text|dialog_text|title)\s*=\s*"((?:[^"\\]|\\.)*)"', re.MULTILINE)
_NOTIFY = re.compile(r"^[^#\n]*?\bnotify-send\b((?:[^\n\\]|\\.)*)", re.MULTILINE | re.DOTALL)
_QUOTED = re.compile(r"""(?<![=\w])"((?:[^"\\]|\\.)*)"|(?<![=\w])'([^']*)'""")
_SHELL_HOLES = re.compile(r"\$\([^()]*\)|\$\{[^{}]*\}|\$\w+|%\w")
_CODE_LIKE = re.compile(r"=>|&&|\|\||[;=]\s|\breturn\b|\)\s*[:?]|\)\.\w+\(|^\s*\{[^{}]*\?\s*$")
_SPOKEN_KEY = re.compile(r"(?:^|[._])(?:labels?|a11y|aria|semantics?|errors?_?log)(?:$|[._A-Z])|[sS]emantic|[aA]11y")


def _blank(match: re.Match[str]) -> str:
    return "\n" * match[0].count("\n")


def markup(src: str) -> Iterator[Shown]:
    """Each run of text between block tags, and each painted attribute."""
    src = _READER_ONLY.sub(_blank, _DROP.sub(_blank, src))
    for hit in _ATTRIBUTE.finditer(src):
        yield Shown(src.count("\n", 0, hit.start(2)) + 1, _HOLES.sub(HOLE, hit[2]))
    flat = _INLINE.sub(lambda m: " " * len(m[0]), _APART.sub("</p>", src))
    for hit in _TEXT.finditer(flat):
        text = _HOLES.sub(HOLE, hit[1])
        if text.strip() and not _CODE_LIKE.search(text):
            line = flat.count("\n", 0, hit.start(1) + len(hit[1]) - len(hit[1].lstrip())) + 1
            yield Shown(line, text)


def android(src: str) -> Iterator[Shown]:
    """Layout attributes and `strings.xml` entries."""
    for hit in _ANDROID.finditer(src):
        yield Shown(src.count("\n", 0, hit.start()) + 1, hit[1])
    for hit in _STRING.finditer(src):
        if not _SPOKEN_KEY.search(hit[1]):
            yield Shown(src.count("\n", 0, hit.start()) + 1, _HOLES.sub(HOLE, hit[2]))


def scene(src: str) -> Iterator[Shown]:
    """The texts of a Godot scene."""
    for hit in _SCENE.finditer(src):
        yield Shown(src.count("\n", 0, hit.start()) + 1, _HOLES.sub(HOLE, hit[1]))


def shell(src: str) -> Iterator[Shown]:
    """What a script says on the desktop: the quoted parts of a `notify-send`."""
    for hit in _NOTIFY.finditer(src):
        line = src.count("\n", 0, hit.start()) + 1
        for part in _QUOTED.finditer(hit[1]):
            yield Shown(line, _SHELL_HOLES.sub(HOLE, part[1] or part[2] or ""))


def word_list(src: str) -> Iterator[Shown]:
    """Each value of an .arb or a locale JSON whose key is not for a screen reader."""
    try:
        data = json.loads(src)
    except ValueError:
        return

    def walk(node: object, key: str) -> Iterator[Shown]:
        if isinstance(node, dict):
            for name, value in node.items():
                if not name.startswith("@"):
                    yield from walk(value, f"{key}.{name}" if key else name)
        elif isinstance(node, list):
            for value in node:
                yield from walk(value, key)
        elif isinstance(node, str) and not _SPOKEN_KEY.search(key):
            at = src.find(json.dumps(node, ensure_ascii=False))
            yield Shown(src.count("\n", 0, max(at, 0)) + 1, _HOLES.sub(HOLE, node))

    yield from walk(data, "")
