"""What a Flutter app may not draw by itself (kuhy, 2026-12-25).

"ALL EXISTING AND NEW apps use ONLY components that we just defined." Each match
is a part that design_system has. A drawing (CustomPaint) and a plain fill
(ColoredBox) stay: a chart, a game board. `pw.` is the pdf package: paper.
"""

from __future__ import annotations

import re

_START = r"(?<!\w)(?<!pw\.)"
_GONE = {
    "ElevatedButton": "FilledButton or OutlinedButton",
    "MaterialButton": "FilledButton or OutlinedButton",
    "RawMaterialButton": "FilledButton or OutlinedButton",
    "ToggleButtons": "SegmentedButton",
    "ButtonBar": "Wrap of buttons",
    "DropdownButton": "AppMenuField",
    "DropdownButtonFormField": "AppMenuField",
    "DropdownMenu": "AppMenuField",
    "Card": "AppCard",
    "Chip": "AppPill, or ActionChip if it takes a tap",
    "RawChip": "FilterChip, ChoiceChip or ActionChip",
    "BottomNavigationBar": "NavigationBar",
    "BottomAppBar": "NavigationBar, or AppPanel",
    "BottomSheet": "showModalBottomSheet",
    "Dialog": "AlertDialog, or a page",
    "SimpleDialog": "AlertDialog",
    "SnackBar": "showToast or showError",
    "MaterialBanner": "AppBanner",
    "ExpansionPanelList": "ExpansionTile",
    "GridTile": "AppPhoto",
    "GridTileBar": "AppPhoto",
    "PaginatedDataTable": "DataTable",
    "Stepper": "AppPageDots",
    "UserAccountsDrawerHeader": "ListTile",
    "DrawerHeader": "ListTile",
    "TabPageSelector": "AppPageDots",
    "InkWell": "AppTap, AppCard(onTap:) or ListTile",
    "InkResponse": "AppTap or IconButton",
    "Ink": "AppCard or AppTap",
    "BoxDecoration": "AppCard, AppPill, AppWell, AppDot or AppQuote",
    "ShapeDecoration": "AppCard, AppPill or AppWell",
    "BoxShadow": "no part casts a shadow",
    "ClipRRect": "AppPhoto or AppCard",
    "OutlineInputBorder": "the theme draws the field",
    "UnderlineInputBorder": "the theme draws the field",
    "ButtonStyle": "the theme draws it, or AppButton.filled(tone)",
}
_CALLS = re.compile(rf"{_START}({'|'.join(_GONE)})(?:\.\w+)?(?:<[^;(]*>)?\(")
_THEMED = (
    "AppBar|Badge|BottomSheet|Button|Card|Checkbox|Chip|DataTable|Dialog|Divider|Drawer|DropdownMenu"
    "|ElevatedButton|ExpansionTile|FilledButton|FloatingActionButton|IconButton|InputDecoration|ListTile"
    "|Menu|MenuBar|MenuButton|NavigationBar|NavigationDrawer|NavigationRail|OutlinedButton|PopupMenu"
    "|ProgressIndicator|Radio|SearchBar|SegmentedButton|Slider|SnackBar|Switch|TabBar|TextButton|Tooltip"
)
# A box with a height right around a button. A width stays: it is layout, a button may fill its row.
_ARGS = r"(?:[^()]|\([^()]*\))*?"  # inside one call: a bracket of an argument is stepped over
_TALL_BUTTON = re.compile(
    rf"{_START}(?:SizedBox(?:\.\w+)?|Container|ConstrainedBox)\({_ARGS}(?<![\w.])"
    r"(?:(?:height|dimension|size)\s*:|constraints\s*:\s*(?:const\s+)?BoxConstraints(?:\.\w+)?\([^()]*[hH]eight[^()]*\))"
    rf"{_ARGS}(?<![\w.])child\s*:\s*(?:const\s+)?(?:Filled|Outlined|Text|Icon)Button\b"
)
_CORNER = "a corner of its own (AppCard, AppPhoto)"
_LINES = (
    (re.compile(rf"{_START}(?:{_THEMED})Theme(?:Data)?(?:\.of)?\("), "a theme of its own for one part"),
    (re.compile(rf"{_START}ThemeData(?:\.\w+)?\("), "a theme of its own (buildLightTheme, withAppComponents)"),
    # Without a bracket too: `(on ? FilledButton.styleFrom : OutlinedButton.styleFrom)(...)`.
    (re.compile(r"\.styleFrom\b"), "a button style of its own (AppButton.filled(tone))"),
    (_TALL_BUTTON, "a button with a height of its own (every button has one size)"),
    (re.compile(r"FilledButton\.tonal"), "a fourth kind of button (OutlinedButton)"),
    (re.compile(r"FloatingActionButton\.(?:small|large)\("), "a second size of the floating button"),
    (re.compile(r"InputDecoration\.collapsed\("), "a field without its look"),
    (re.compile(r"MaterialTapTargetSize\.shrinkWrap"), "a shrunk control"),
    (re.compile(rf"{_START}BorderRadius(?:Directional)?\.\w+\(|{_START}(?:Rounded|Beveled|Continuous)\w+Border\("), _CORNER),
    (re.compile(r"""import\s+['"]package:(?:flutter/|cupertino_ui/)cupertino"""), "the look of another system"),
)
# Arguments that give one shared control a size, a density or a fill of its own.
_OWN = tuple(
    (re.compile(control), re.compile(rf"(?<![\w.])({arguments})\s*:"))
    for control, arguments in (
        (
            r"(?:Checkbox|Radio|Switch)?ListTile(?:\.adaptive)?|ExpansionTile",
            "dense|visualDensity|minTileHeight|minVerticalPadding|tileColor|selectedTileColor|shape",
        ),
        (r"IconButton(?:\.\w+)?", "iconSize|constraints|padding|visualDensity"),
        (
            r"(?:Action|Choice|Filter|Input)Chip",
            "labelStyle|visualDensity|backgroundColor|selectedColor|color|side|shape|padding|labelPadding",
        ),
        (r"(?:Sliver)?AppBar", "toolbarHeight|backgroundColor|elevation|shape"),
        (r"AppCard", "color|elevation|shape"),
        (r"LinearProgressIndicator", "minHeight|backgroundColor|borderRadius"),
        (r"InputDecoration", "filled|fillColor|isDense|isCollapsed|border|enabledBorder|focusedBorder|constraints"),
        (r"FloatingActionButton(?:\.extended)?", "backgroundColor|foregroundColor|elevation|shape|mini"),
        (r"AlertDialog|showModalBottomSheet", "backgroundColor|elevation|shape"),
        (r"GestureDetector", "onTap|onLongPress|onSecondaryTap"),
    )
)
_CALL = re.compile(r"([\w.]+)(?:<[^()]*>)?\s*$")
_RADIUS = re.compile(rf"{_START}Radius\.\w+\(")
_DRAWN = re.compile(r"(?:\w+\.)?RRect\.\w+|.*\.arcToPoint")  # only a canvas takes these: a chart, a sign
_DRAWS = re.compile(r"\.arcToPoint\(|(?<!Clip)RRect\.\w+\(")
_MATERIAL = re.compile(rf"{_START}Material\((?![^()]*MaterialType\.transparency)")


def _callee(text: str, at: int) -> str:
    """The name of the call that the argument at this place belongs to, or nothing."""
    depth = 0
    for place in range(at - 1, -1, -1):
        if text[place] in ")]}":
            depth += 1
        elif text[place] in "([{":
            if depth == 0:
                name = _CALL.search(text[max(0, place - 80) : place]) if text[place] == "(" else None
                return name[1] if name else ""
            depth -= 1
    return ""


def dart_looks(text: str) -> list[tuple[int, str]]:
    """Line and kind of each local look in one Dart file."""
    # A comment line keeps its place, so offsets still give the line.
    code = re.sub(r"(?m)^\s*//.*$", "", text)
    found = [(m.start(), f"{m[1]}: {_GONE[m[1]]}") for m in _CALLS.finditer(code)]
    found += [(m.start(), kind) for pattern, kind in _LINES for m in pattern.finditer(code)]
    for control, argument in _OWN:
        for match in argument.finditer(code):
            name = _callee(code, match.start())
            if control.fullmatch(name):
                found.append((match.start(), f"`{match[1]}` of {name}"))
    draws = bool(_DRAWS.search(code))  # then a radius in a variable is the drawing's
    for match in _RADIUS.finditer(code):
        name = _callee(code, match.start())
        if not (_DRAWN.fullmatch(name) or (draws and not name)):
            found.append((match.start(), _CORNER))
    found += [(m.start(), "Material: AppCard or AppPanel") for m in _MATERIAL.finditer(code)]
    return sorted({(code.count("\n", 0, at) + 1, kind) for at, kind in found})
