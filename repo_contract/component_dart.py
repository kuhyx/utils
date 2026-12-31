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
    # kuhy, 2026-12-30: "Remove completely and replace with checkboxes".
    "Radio": "Checkbox",
    "RadioGroup": "Checkbox or CheckboxListTile, one of them ticked",
    "RadioListTile": "CheckboxListTile",
    "RadioMenuButton": "CheckboxMenuButton",
    "CupertinoRadio": "Checkbox",
    # Parts that became a variant of another part in design_system 0.8.0.
    "AppHoldButton": "a button, then confirmDestructive(wait:)",
    "AppFab": "AppButton.floating",
    "AppSliderMarks": "Slider",
    # kuhy, 2026-12-30: no banner, no held button, no marked slider: other parts do their work.
    "AppBanner": "AppCard with a ListTile, or showToast for news that passes",
    "MaterialBanner": "AppCard with a ListTile, or showToast for news that passes",
    "AppSlider": "Slider",
    # kuhy, 2026-12-31: "get rid of it everywhere, it just wastes precious vertical space".
    "AppBar": "AppPage(name:, actions:, tabs:)",
    "SliverAppBar": "AppPage(name:, actions:, tabs:)",
    "PreferredSize": "AppPage(tabs:)",
    # kuhy, 2026-12-31: "Replace switchss with check boxes"; a key: "why not just use a button? Like a floating one".
    "Switch": "Checkbox",
    "SwitchListTile": "CheckboxListTile",
    "CupertinoSwitch": "Checkbox",
    "AppKey": "AppButton.floating",
}
_CALLS = re.compile(rf"{_START}({'|'.join(_GONE)})(?:\.\w+)?(?:<[^;(]*>)?\(")
_THEMED = (
    "AppBar|Badge|BottomSheet|Button|Card|Checkbox|Chip|DataTable|Dialog|Divider|Drawer|DropdownMenu"
    "|ElevatedButton|ExpansionTile|FilledButton|FloatingActionButton|IconButton|InputDecoration|ListTile"
    "|Menu|MenuBar|MenuButton|NavigationBar|NavigationDrawer|NavigationRail|OutlinedButton|PopupMenu"
    "|ProgressIndicator|Radio|SearchBar|SegmentedButton|Slider|SnackBar|Switch|TabBar|TextButton|Tooltip"
)
# A box with a height around a button, or a Row that stretches it. A width stays: it is layout, a button may fill its row.
_BUTTON = re.compile(rf"{_START}(?:Filled|Outlined|Text|Icon)Button(?:\.\w+)?\(")
_BOXES = re.compile(r"SizedBox(?:\.\w+)?|Container|ConstrainedBox")
_HEIGHT = re.compile(
    r"(?<![\w.])(?:(?:height|dimension|size)\s*:|constraints\s*:\s*(?:const\s+)?BoxConstraints(?:\.\w+)?\([^()]*[hH]eight)"
)
_STRETCH = re.compile(r"(?<![\w.])crossAxisAlignment\s*:\s*[\w.]*\bstretch\b")
_HANDS_ON = {"Expanded", "Flexible", "Padding", "Tooltip", "Semantics", "Focus"}  # the child gets the height it is given
_CORNER = "a corner of its own (AppCard, AppPhoto)"
_LINES = (
    (re.compile(rf"{_START}(?:{_THEMED})Theme(?:Data)?(?:\.of)?\("), "a theme of its own for one part"),
    (re.compile(rf"{_START}ThemeData(?:\.\w+)?\("), "a theme of its own (buildLightTheme, withAppComponents)"),
    # Without a bracket too: `(on ? FilledButton.styleFrom : OutlinedButton.styleFrom)(...)`.
    (re.compile(r"\.styleFrom\b"), "a button style of its own (AppButton.filled(tone))"),
    (re.compile(rf"{_START}AppButton\.hold\b"), "a held button (a button, then confirmDestructive(wait:))"),
    (re.compile(r"(?<![\w.])appBar\s*:(?!\s*null\b)"), "a top bar (AppPage)"),
    (re.compile(r"FilledButton\.tonal"), "a fourth kind of button (OutlinedButton)"),
    (re.compile(r"FloatingActionButton\.(?:small|large)\("), "a second size of the floating button"),
    (re.compile(r"InputDecoration\.collapsed\("), "a field without its look"),
    (re.compile(r"MaterialTapTargetSize\.shrinkWrap"), "a shrunk control"),
    (re.compile(rf"{_START}Icons\.radio_button_(?:checked|on)(?:_\w+)?\b"), "a homemade radio (Checkbox, CheckboxListTile)"),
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
        (r"AppCard", "color|elevation|shape"),
        (r"LinearProgressIndicator", "color|valueColor|minHeight|backgroundColor|borderRadius"),
        (r"InputDecoration", "filled|fillColor|isDense|isCollapsed|border|enabledBorder|focusedBorder|constraints"),
        (r"FloatingActionButton(?:\.extended)?", "backgroundColor|foregroundColor|elevation|shape|mini"),
        (r"AlertDialog|showModalBottomSheet", "backgroundColor|elevation|shape"),
        (r"GestureDetector", "onTap|onLongPress|onSecondaryTap"),
        # A face of its own on a menu: AppMenuField shows the pick, a MenuAnchor opens from any shared button.
        (r"PopupMenuButton", "child"),
    )
)
_CALL = re.compile(r"([\w.]+)(?:<(?:[^()]|\(\))*>)?\s*$")
_RADIUS = re.compile(rf"{_START}Radius\.\w+\(")
_DRAWN = re.compile(r"(?:\w+\.)?RRect\.\w+|.*\.arcToPoint")  # only a canvas takes these: a chart, a sign
_DRAWS = re.compile(r"\.arcToPoint\(|(?<!Clip)RRect\.\w+\(")
_MATERIAL = re.compile(rf"{_START}Material\((?![^()]*MaterialType\.transparency)")


def _bracket(text: str, at: int) -> int:
    """Where the bracket opens that this place is in; -1 outside of all."""
    depth = 0
    for place in range(at - 1, -1, -1):
        if text[place] in ")]}":
            depth += 1
        elif text[place] in "([{":
            if depth == 0:
                return place
            depth -= 1
    return -1


def _callee(text: str, at: int) -> str:
    """The name of the call that the argument at this place belongs to, or nothing."""
    place = _bracket(text, at)
    name = _CALL.search(text[max(0, place - 80) : place]) if text[place : place + 1] == "(" else None
    return name[1] if name else ""


def _gives_height(code: str, at: int) -> int | None:
    """Where the box or the Row opens that makes the button at this place higher."""
    while (place := _bracket(code, at)) >= 0:
        name = _callee(code, at)
        own = _HEIGHT if _BOXES.fullmatch(name) else _STRETCH if name == "Row" else None
        if own and any(_bracket(code, m.start()) == place for m in own.finditer(code, place)):
            return place
        if code[place] != "[" and name not in _HANDS_ON:
            return None
        at = place
    return None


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
    tall = {place for m in _BUTTON.finditer(code) if (place := _gives_height(code, m.start())) is not None}
    found += [(at, "a button with a height of its own (every button has one size)") for at in tall]
    draws = bool(_DRAWS.search(code))  # then a radius in a variable is the drawing's
    for match in _RADIUS.finditer(code):
        name = _callee(code, match.start())
        if not (_DRAWN.fullmatch(name) or (draws and not name)):
            found.append((match.start(), _CORNER))
    found += [(m.start(), "Material: AppCard or AppPanel") for m in _MATERIAL.finditer(code)]
    return sorted({(code.count("\n", 0, at) + 1, kind) for at, kind in found})
