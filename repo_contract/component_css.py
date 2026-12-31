"""What a web page may not draw by itself (kuhy, 2026-12-25).

The page places the shared parts (margin, grid, width). A rule that gives a part
a look, or that draws a box of its own, is a second look for the same thing.
"""

from __future__ import annotations

import re

_PARTS = (
    r"btn(?:-\w+)?|icon-btn|fab|chip|card|banner|badge|pill|toast|bottom-bar|side-bar|list-row"
    r"|segmented|tabs|menu|sheet|dialog|field|spinner|tap|photo|viewer|drop-zone|well|dot|quote|bar|tooltip|stepper|empty"
)
_TAGS = r"button|input|select|textarea|dialog|progress|table|summary|pre|kbd|blockquote"
_CONTROL = re.compile(rf"(?:^|[\s>+~(])(?:(?:{_TAGS})(?![\w-])|\.(?:{_PARTS})(?![\w-]))[^\s>+~]*$")
_NOTHING = r"(?!\s*(?:0(?:px)?|none|transparent|inherit|unset|initial)\s*(?:!important\s*)?(?:;|$))"
_LOOK = re.compile(
    r"(?:^|;)\s*(?:background(?:-color)?|color|border(?:-(?:color|radius|style|width))?|box-shadow"
    r"|font(?:-(?:size|family|weight))?|cursor)\s*:"
)
_CORNER = re.compile(rf"(?:^|;)\s*border(?:-\w+)*-radius\s*:{_NOTHING}")
_BOX = re.compile(rf"(?:^|;)\s*(?:background(?:-color)?|border(?:-(?:color|style|width))?)\s*:{_NOTHING}")
_SHADOW = re.compile(rf"(?:^|;)\s*box-shadow\s*:{_NOTHING}")
_POINTER = re.compile(r"(?:^|;)\s*cursor\s*:\s*pointer")
_RULE = re.compile(r"([^{};]+)\{([^{}]*)\}")
_STYLE = re.compile(r"(<style\b[^>]*>)(.*?)</style>", re.S)
_TAG = re.compile(r"<([a-z][\w-]*)\b((?:[^<>\"'{]|\"[^\"]*\"|'[^']*'|\{[^{}]*\})*)>")
_CLASS = re.compile(r"(?<![\w-])class(?:Name)?\s*=\s*(\"[^\"]*\"|'[^']*'|\{[^{}]*\})")
_INLINE = re.compile(r"(?<![\w-])style\s*=\s*(?:\"([^\"{]*)\"|'([^'{]*)')")
_WORD = re.compile(r"(?<![\w-])[a-zA-Z][\w-]*")
_IS_PART = re.compile(rf"(?:{_PARTS})$")
_IS_TAG = re.compile(rf"(?:{_TAGS})$")
_ICON_ONLY = re.compile(r">\s*(?:<svg\b[^>]*>(?:(?!</?svg\b).)*</svg>|<\w*Icon\b[^<>]*/>)\s*</(?:a|button)>", re.S)
# Any tag, open or closed, also a component's; the tags that hold nothing.
_ANY_TAG = re.compile(r"<(/?)([a-zA-Z][\w.-]*)((?:[^<>\"'{]|\"[^\"]*\"|'[^']*'|\{[^{}]*\})*)>")
_VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
_RADIO = re.compile(r"(?<![\w-])type\s*=\s*(?:\{\s*)?[\"']radio[\"']")
# kuhy, 2026-12-31: "Replace switchss with check boxes".
_SWITCH = re.compile(r"(?<![\w-])role\s*=\s*(?:\{\s*)?[\"']switch[\"']")
# Parts that kuhy took out: no banner (2026-12-30), no top bar on any page (2026-12-31).
_GONE = {"banner": ".card with a .list-row, .toast", "top-bar": ".page-actions, .tabs"}
# The names that the shared CSS itself reads beside a part.
_STATE = re.compile(r"(?:is-(?:on|info|success|warning|danger|hollow)|has-tone|on-image|sticky-head|mono|actions|bare)$")


def _blank(text: str, pattern: str) -> str:
    """The text without these matches; each keeps its length and its lines."""
    return re.sub(pattern, lambda m: re.sub(r"[^\n]", " ", m.group()), text, flags=re.S)


def _picks(selector: str) -> list[str]:
    """The selectors of a rule: split at each comma that no bracket holds."""
    picks, depth = [""], 0
    for char in selector:
        depth += (char in "([") - (char in ")]")
        if char == "," and depth == 0:
            picks.append("")
        else:
            picks[-1] += char
    return [pick.strip() for pick in picks]


def _look(body: str) -> str | None:
    if _CORNER.search(body) and _BOX.search(body):
        return "is a box of its own (.card, .pill, .well)"
    if _SHADOW.search(body):
        return "casts a shadow"
    return "is a homemade button (.tap, <button>)" if _POINTER.search(body) else None


def companions(page: str) -> set[str]:
    """The page's own classes that sit on a shared part."""
    found: set[str] = set()
    for tag in _TAG.finditer(page):
        for value in _CLASS.finditer(tag[2]):
            names = set(_WORD.findall(value[1]))
            if _IS_TAG.match(tag[1]) or any(_IS_PART.match(name) for name in names):
                found |= {name for name in names if not _IS_PART.match(name) and not _STATE.match(name)}
    return found


def _has_words(tag: re.Match[str]) -> bool:
    """Whether the tag is the button for words: by a class, or a <button> that is no other part."""
    names = {name for value in _CLASS.finditer(tag[2]) for name in _WORD.findall(value[1])}
    parts = {name for name in names if _IS_PART.match(name)}
    return "icon-btn" not in parts and (any(re.match(r"btn(?:-|$)", name) for name in parts) or (tag[1] == "button" and not parts))


def _radios(markup: str) -> list[int]:
    """Where a radio is on show. In a chip or a segment it does the work and is not seen; elsewhere it is a checkbox."""
    found: list[int] = []
    around: list[tuple[str, set[str]]] = []
    for tag in _ANY_TAG.finditer(markup):
        closes, name, rest = tag.groups()
        if closes:
            last = next((at for at in reversed(range(len(around))) if around[at][0] == name), len(around))
            del around[last:]
        elif name == "input" and _RADIO.search(rest):
            if not {"chip", "segmented"} & {word for _, words in around for word in words}:
                found.append(tag.start())
        elif name not in _VOID and not rest.endswith("/"):
            around.append((name, {word for value in _CLASS.finditer(rest) for word in _WORD.findall(value[1])}))
    return found


def css_looks(text: str, beside: frozenset[str] = frozenset()) -> list[tuple[int, str]]:
    """Line and selector of each rule that draws; `beside`: classes on shared parts."""
    bare = _blank(text, r"/\*.*?\*/")
    found = []
    for rule in _RULE.finditer(bare):
        picks = _picks(rule[1])
        part = next((p for p in picks if _CONTROL.search(p) or beside & set(re.findall(r"\.([\w-]+)", p.split()[-1] if p else ""))), None)
        kind = "restyles a shared part" if part and _LOOK.search(rule[2]) else _look(rule[2])
        if kind:
            start = rule.start() + len(rule[1]) - len(rule[1].lstrip())
            found.append((bare.count("\n", 0, start) + 1, f"`{part or picks[0]}` {kind}"))
    return found


def page_looks(text: str, beside: frozenset[str] = frozenset()) -> list[tuple[int, str]]:
    """The same for the <style> blocks and the style="" of a page or a component."""
    found = [
        (text.count("\n", 0, block.start(2)) + line, look)
        for block in _STYLE.finditer(_blank(text, r"<script\b.*?</script>|<!--.*?-->"))
        for line, look in css_looks(block[2], beside)
    ]
    markup = _blank(text, r"<(style|script)\b.*?</\1>|<!--.*?-->")
    found += [(markup.count("\n", 0, at) + 1, "a radio (<input type=\"checkbox\">, .chip, .segmented)") for at in _radios(markup)]
    for tag in _TAG.finditer(markup):
        if _SWITCH.search(tag[2]):
            found.append((markup.count("\n", 0, tag.start()) + 1, f"a switch on <{tag[1]}> (a checkbox without role)"))
        for gone, instead in _GONE.items():
            if any(gone in _WORD.findall(value[1]) for value in _CLASS.finditer(tag[2])):
                found.append((markup.count("\n", 0, tag.start()) + 1, f"a {gone} on <{tag[1]}> ({instead})"))
        if _has_words(tag) and _ICON_ONLY.match(markup, tag.end() - 1):
            found.append((markup.count("\n", 0, tag.start()) + 1, f"<{tag[1]}> with only an icon (.icon-btn)"))
        for style in _INLINE.finditer(tag[2]):
            body = style[1] or style[2] or ""
            names = {name for value in _CLASS.finditer(tag[2]) for name in _WORD.findall(value[1])}
            shared = _IS_TAG.match(tag[1]) or any(_IS_PART.match(name) for name in names)
            kind = "restyles a shared part" if shared and _LOOK.search(body) else _look(body)
            if kind:
                found.append((text.count("\n", 0, tag.start()) + 1, f"style on <{tag[1]}> {kind}"))
    return sorted(found)
