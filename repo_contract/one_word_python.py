"""Shown texts in Python: Tk, Qt and GTK windows, `notify-send`, and HTML made in code (rule: one_word.py)."""

from __future__ import annotations

import ast
import re
from collections.abc import Callable, Iterator

from repo_contract.one_word_code import (
    BUILDERS,
    FIELDS,
    PAINTED,
    SILENT,
    SPOKEN,
    UNSEEN,
    Shown,
)
from repo_contract.one_word_count import HOLE

_TOOLKIT = re.compile(
    r"^\s*(?:import|from)\s+(?:tkinter|customtkinter|PyQt\d|PySide\d|gi\b|textual|gatelock)", re.MULTILINE
)
# Drawing with it; a module that only takes a window's type reports to a log or a caller
_DRAWS = re.compile(
    r"\b(?:\w*(?:Label|Button|Toplevel|Entry|Text|Canvas|Menu|Window|Dialog|Widget|Tk|Static|LabelFrame)|create_text"
    r"|messagebox\.\w+|configure|setText)\(|\btext\s*="
)
# Python names for what goes to a log, an exception or an agent, though a widget may use the same word
_ASIDE = {"msg", "detail", "details", "summary", "note", "description", "help", "doc", "error", "err", "commit_message"}
# Patterns and date formats, never shown as they are
_PATTERN = re.compile(r"^(?:re\.\w+|(?:.*\.)?str[fp]time)$")
Page = Callable[[str], Iterator[Shown]]


def _text(node: ast.AST) -> str | None:
    """The text of a literal, an f-string, or two of them added; live parts are HOLE."""
    if isinstance(node, ast.Constant):
        return node.value if isinstance(node.value, str) else None
    if isinstance(node, ast.JoinedStr):
        return "".join(_text(part) or HOLE for part in node.values)
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        left, right = _text(node.left), _text(node.right)
        return None if left is None and right is None else (left or HOLE) + (right or HOLE)
    return None


def _called(node: ast.Call) -> str:
    """`a.b.setText` for that call; the first part may be any expression."""
    names, func = [], node.func
    while isinstance(func, ast.Attribute):
        names.append(func.attr)
        func = func.value
    return ".".join(reversed([*names, func.id if isinstance(func, ast.Name) else ""])).strip(".")


class _Reader:
    """Walks a module and keeps what a screen shows."""

    def __init__(self, ui: bool, page: Page, raised: set[str]) -> None:
        self.ui, self.page, self.raised, self.out = ui, page, raised, []

    def read(self, node: ast.AST, painted: bool) -> None:
        """Take the texts under `node`; `painted`: would a bare text here be on the screen?"""
        text = _text(node)
        if text is not None:
            if "</" in text:
                self.out += [Shown(node.lineno + hit.line - 1, hit.text) for hit in self.page(f">{text}<")]
            elif painted:
                self.out.append(Shown(node.lineno, text.replace("\n", " ")))
            return
        if isinstance(node, ast.Call):
            self._call(node)
        elif isinstance(node, (ast.Assign, ast.AnnAssign)):
            goal = node.targets[0] if isinstance(node, ast.Assign) else node.target
            name = goal.attr if isinstance(goal, ast.Attribute) else goal.id if isinstance(goal, ast.Name) else ""
            if node.value:
                hidden = name in _ASIDE | self.raised or bool(UNSEEN.match(name.lower()) or UNSEEN.match(ast.unparse(goal)))
                self.read(node.value, name not in self.raised and (bool(FIELDS.match(name)) or (self.ui and not hidden)))
        elif isinstance(node, ast.Dict):
            for key, value in zip(node.keys, node.values, strict=True):
                name = key.value if isinstance(key, ast.Constant) and isinstance(key.value, str) else ""
                self.read(value, self._argument(name) if name else painted)
        elif isinstance(node, ast.Tuple) and len(node.elts) > 1 and _font(node):
            return
        elif isinstance(node, (ast.List, ast.Tuple)) and node.elts and _text(node.elts[0]) == "notify-send":
            for part in node.elts[1:]:
                self.read(part, not (_text(part) or "-").startswith("-"))
        elif isinstance(node, (ast.Raise, ast.Assert, ast.Compare, ast.Subscript, ast.Import, ast.ImportFrom)):
            return
        elif isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant):
            return  # a docstring
        elif isinstance(node, ast.Return):
            if node.value:
                self.read(node.value, self.ui)
        elif isinstance(node, ast.IfExp):
            self.read(node.body, painted)
            self.read(node.orelse, painted)
        else:
            kept = painted and isinstance(node, (ast.List, ast.Tuple, ast.BoolOp, ast.Starred, ast.BinOp))
            for child in ast.iter_child_nodes(node):
                self.read(child, kept)

    def _argument(self, name: str) -> bool:
        if SPOKEN.search(name) or name in _ASIDE:
            return False
        return bool(PAINTED.match(name)) or (self.ui and not UNSEEN.match(name))

    def _call(self, node: ast.Call) -> None:
        name = _called(node)
        if _PATTERN.match(name):
            return
        silent = bool(SILENT.match(name) or SPOKEN.search(name))
        self.read(node.func, painted=False)
        for value in node.args:
            self.read(value, not silent and (self.ui or bool(BUILDERS.match(name))))
        for keyword in node.keywords:
            self.read(keyword.value, not silent and self._argument(keyword.arg or ""))


def _font(node: ast.Tuple) -> bool:
    """("DejaVu Sans", 12, "bold")"""
    second = node.elts[1]
    return isinstance(node.elts[0], ast.Constant) and isinstance(second, ast.Constant) and isinstance(second.value, int)


def _raised(tree: ast.AST) -> set[str]:
    """Names of texts that go into an exception: `raise ValueError(message)`."""
    calls = (node.exc for node in ast.walk(tree) if isinstance(node, ast.Raise))
    return {arg.id for call in calls if isinstance(call, ast.Call) for arg in call.args if isinstance(arg, ast.Name)}


def python(src: str, page: Page) -> Iterator[Shown]:
    """Every text a Python file paints; a file that does not parse has none."""
    try:
        tree = ast.parse(src)
    except (SyntaxError, ValueError):
        return
    reader = _Reader(bool(_TOOLKIT.search(src) and _DRAWS.search(src)), page, _raised(tree))
    reader.read(tree, painted=False)
    yield from reader.out
