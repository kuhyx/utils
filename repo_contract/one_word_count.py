"""How many explaining words a shown text has (rule and scope: one_word.py)."""

from __future__ import annotations

import re

HOLE = "\x00"  # stands for live data put into a text
_UNITS = frozenset(
    "am pm ms sec min mins hr hrs px dp pt mm cm dm km kg mg ml dl kb mb gb tb kib mib gib kbps mbps gbps fps hz khz mhz"
    " ghz kcal kj kwh kw pln zł zl usd eur gbp gr rpm bpm db dpi mph kmh lb lbs oz ft wpm xp hp mah lm lx utc vs".split()
)
_TAGS = re.compile(r"<[^<>]*>")
_ENTITY = re.compile(r"&#?\w+;")
_LETTERS = re.compile(r"[^\W\d_]")
_CODE = re.compile(r"\w*[_/\\@#=<>{}|$~]|\w+\.\w|\w+:\w|--?\w|.*\d")
# A browser's name for a server, a cookie, and what `toString` says of an object: `Size(width: 3)`
_MACHINE = re.compile(r"\bMozilla/\d|;\s*Max-Age=|^[A-Z]\w*\(\w+: ")


def words(text: str) -> list[str]:
    """The words of `text`. Numbers, units, single letters, paths, keys and live data are none."""
    plain = _ENTITY.sub(" ", _TAGS.sub(" ", text)).replace("\\n", " ").replace("\\t", " ")
    out = []
    for token in plain.split():
        token = token.strip(".,;:!?…\"'“”„‘’()[]·•–—-+*&%°′″→←↑↓×")
        if HOLE in token or len(_LETTERS.findall(token)) < 2:
            continue
        if token.lower() in _UNITS or _CODE.match(token):
            continue
        out.append(token)
    return out


def too_long(text: str, names: frozenset[str] = frozenset()) -> bool:
    """True for more than one word, once the apps' own names are taken out."""
    if _MACHINE.search(text):
        return False
    for name in sorted(names, key=len, reverse=True):
        text = re.sub(rf"(?<!\w){re.escape(name)}(?!\w)", " ", text)
    return len(words(text)) > 1
