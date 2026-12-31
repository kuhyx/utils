import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/looks.dart';

const Map<String, String> _gone = {
  'ElevatedButton': 'FilledButton or OutlinedButton',
  'MaterialButton': 'FilledButton or OutlinedButton',
  'RawMaterialButton': 'FilledButton or OutlinedButton',
  'ToggleButtons': 'SegmentedButton',
  'ButtonBar': 'Wrap of buttons',
  'DropdownButton': 'AppMenuField',
  'DropdownButtonFormField': 'AppMenuField',
  'DropdownMenu': 'AppMenuField',
  'Card': 'AppCard',
  'Chip': 'AppPill, or ActionChip if it takes a tap',
  'RawChip': 'FilterChip, ChoiceChip or ActionChip',
  'BottomNavigationBar': 'NavigationBar',
  'BottomAppBar': 'NavigationBar, or AppPanel',
  'BottomSheet': 'showModalBottomSheet',
  'Dialog': 'AlertDialog, or a page',
  'SimpleDialog': 'AlertDialog',
  'SnackBar': 'showToast or showError',
  'ExpansionPanelList': 'ExpansionTile',
  'GridTile': 'AppPhoto',
  'GridTileBar': 'AppPhoto',
  'PaginatedDataTable': 'DataTable',
  'Stepper': 'AppPageDots',
  'UserAccountsDrawerHeader': 'ListTile',
  'DrawerHeader': 'ListTile',
  'TabPageSelector': 'AppPageDots',
  'InkWell': 'AppTap, AppCard(onTap:) or ListTile',
  'InkResponse': 'AppTap or IconButton',
  'Ink': 'AppCard or AppTap',
  'BoxDecoration': 'AppCard, AppPill, AppWell, AppDot or AppQuote',
  'ShapeDecoration': 'AppCard, AppPill or AppWell',
  'BoxShadow': 'no part casts a shadow',
  'ClipRRect': 'AppPhoto or AppCard',
  'OutlineInputBorder': 'the theme draws the field',
  'UnderlineInputBorder': 'the theme draws the field',
  'ButtonStyle': 'the theme draws it, or AppButton.filled(tone)',
  'Radio': 'Checkbox',
  'RadioGroup': 'Checkbox or CheckboxListTile, one of them ticked',
  'RadioListTile': 'CheckboxListTile',
  'RadioMenuButton': 'CheckboxMenuButton',
  'CupertinoRadio': 'Checkbox',
  'AppHoldButton': 'a button, then confirmDestructive(wait:)',
  'AppFab': 'AppButton.floating',
  'AppSliderMarks': 'Slider',
  'AppBanner': 'AppCard with a ListTile, or showToast for news that passes',
  'MaterialBanner':
      'AppCard with a ListTile, or showToast for news that passes',
  'AppSlider': 'Slider',
  'AppBar': 'AppPage(name:, actions:, tabs:)',
  'SliverAppBar': 'AppPage(name:, actions:, tabs:)',
  'PreferredSize': 'AppPage(tabs:)',
  'Switch': 'Checkbox',
  'SwitchListTile': 'CheckboxListTile',
  'CupertinoSwitch': 'Checkbox',
  'AppKey': 'AppButton.floating',
};
final RegExp _calls = pythonRegExp(
  r'(?<!\w)(?<!pw\.)(ElevatedButton|MaterialButton|RawMaterialButton|ToggleButtons|ButtonBar|DropdownButton|DropdownButtonFormField|DropdownMenu|Card|Chip|RawChip|BottomNavigationBar|BottomAppBar|BottomSheet|Dialog|SimpleDialog|SnackBar|ExpansionPanelList|GridTile|GridTileBar|PaginatedDataTable|Stepper|UserAccountsDrawerHeader|DrawerHeader|TabPageSelector|InkWell|InkResponse|Ink|BoxDecoration|ShapeDecoration|BoxShadow|ClipRRect|OutlineInputBorder|UnderlineInputBorder|ButtonStyle|Radio|RadioGroup|RadioListTile|RadioMenuButton|CupertinoRadio|AppHoldButton|AppFab|AppSliderMarks|AppBanner|MaterialBanner|AppSlider|AppBar|SliverAppBar|PreferredSize|Switch|SwitchListTile|CupertinoSwitch|AppKey)(?:\.\w+)?(?:<[^;(]*>)?\(',
);

/// A box with a height around a button, or a Row that stretches it. A width
/// stays: it is layout, a button may fill its row.
final RegExp _button = pythonRegExp(
  r'(?<!\w)(?<!pw\.)(?:Filled|Outlined|Text|Icon)Button(?:\.\w+)?\(',
);
final RegExp _boxes = pythonRegExp(
  r'SizedBox(?:\.\w+)?|Container|ConstrainedBox',
  full: true,
);
final RegExp _height = pythonRegExp(
  r'(?<![\w.])(?:(?:height|dimension|size)\s*:|constraints\s*:\s*(?:const\s+)?BoxConstraints(?:\.\w+)?\([^()]*[hH]eight)',
);
final RegExp _stretch = pythonRegExp(
  r'(?<![\w.])crossAxisAlignment\s*:\s*[\w.]*\bstretch\b',
);

/// The child gets the height that these are given.
const Set<String> _handsOn = {
  'Expanded',
  'Flexible',
  'Focus',
  'Padding',
  'Semantics',
  'Tooltip',
};
const String _corner = 'a corner of its own (AppCard, AppPhoto)';

/// A letter in brackets keeps a rule from finding its own source.
final List<(RegExp, String)> _lines = [
  for (final (pattern, kind) in const [
    (
      r'(?<!\w)(?<!pw\.)(?:AppBar|Badge|BottomSheet|Button|Card|Checkbox|Chip|DataTable|Dialog|Divider|Drawer|DropdownMenu|ElevatedButton|ExpansionTile|FilledButton|FloatingActionButton|IconButton|InputDecoration|ListTile|Menu|MenuBar|MenuButton|NavigationBar|NavigationDrawer|NavigationRail|OutlinedButton|PopupMenu|ProgressIndicator|Radio|SearchBar|SegmentedButton|Slider|SnackBar|Switch|TabBar|TextButton|Tooltip)Theme(?:Data)?(?:\.of)?\(',
      'a theme of its own for one part',
    ),
    (
      r'(?<!\w)(?<!pw\.)Theme[D]ata(?:\.\w+)?\(',
      'a theme of its own (buildLightTheme, withAppComponents)',
    ),
    (r'\.style[F]rom\b', 'a button style of its own (AppButton.filled(tone))'),
    (
      r'(?<!\w)(?<!pw\.)AppButton\.hold\b',
      'a held button (a button, then confirmDestructive(wait:))',
    ),
    (r'(?<![\w.])appBar\s*:(?!\s*null\b)', 'a top bar (AppPage)'),
    (r'FilledButton\.tonal', 'a fourth kind of button (OutlinedButton)'),
    (
      r'FloatingActionButton\.(?:small|large)\(',
      'a second size of the floating button',
    ),
    (r'InputDecoration\.collapsed\(', 'a field without its look'),
    (r'MaterialTapTargetSize\.shrinkWrap', 'a shrunk control'),
    (
      r'(?<!\w)(?<!pw\.)Icons\.radio_button_(?:checked|on)(?:_\w+)?\b',
      'a homemade radio (Checkbox, CheckboxListTile)',
    ),
    (
      r'(?<!\w)(?<!pw\.)BorderRadius(?:Directional)?\.\w+\(|(?<!\w)(?<!pw\.)(?:Rounded|Beveled|Continuous)\w+Border\(',
      'a corner of its own (AppCard, AppPhoto)',
    ),
    (
      r'''import\s+['"]package:(?:flutter/|cupertino_ui/)cupertino''',
      'the look of another system',
    ),
  ])
    (pythonRegExp(pattern), kind),
];

/// Arguments that give one shared control a size, a density or a fill of its
/// own.
final List<(RegExp, RegExp)> _own = [
  for (final (control, argument) in const [
    (
      r'(?:Checkbox|Radio|Switch)?ListTile(?:\.adaptive)?|ExpansionTile',
      r'(?<![\w.])(dense|visualDensity|minTileHeight|minVerticalPadding|tileColor|selectedTileColor|shape)\s*:',
    ),
    (
      r'IconButton(?:\.\w+)?',
      r'(?<![\w.])(iconSize|constraints|padding|visualDensity)\s*:',
    ),
    (
      '(?:Action|Choice|Filter|Input)Chip',
      r'(?<![\w.])(labelStyle|visualDensity|backgroundColor|selectedColor|color|side|shape|padding|labelPadding)\s*:',
    ),
    ('AppCard', r'(?<![\w.])(color|elevation|shape)\s*:'),
    (
      'LinearProgressIndicator',
      r'(?<![\w.])(color|valueColor|minHeight|backgroundColor|borderRadius)\s*:',
    ),
    (
      'InputDecoration',
      r'(?<![\w.])(filled|fillColor|isDense|isCollapsed|border|enabledBorder|focusedBorder|constraints)\s*:',
    ),
    (
      r'FloatingActionButton(?:\.extended)?',
      r'(?<![\w.])(backgroundColor|foregroundColor|elevation|shape|mini)\s*:',
    ),
    (
      'AlertDialog|showModalBottomSheet',
      r'(?<![\w.])(backgroundColor|elevation|shape)\s*:',
    ),
    ('GestureDetector', r'(?<![\w.])(onTap|onLongPress|onSecondaryTap)\s*:'),
    ('PopupMenuButton', r'(?<![\w.])(child)\s*:'),
  ])
    (pythonRegExp(control, full: true), pythonRegExp(argument)),
];
final RegExp _call = pythonRegExp(r'([\w.]+)(?:<(?:[^()]|\(\))*>)?\s*$');
final RegExp _radius = pythonRegExp(r'(?<!\w)(?<!pw\.)Radius\.\w+\(');

/// Only a canvas takes these: a chart, a sign.
final RegExp _drawn = pythonRegExp(
  r'(?:\w+\.)?RRect\.\w+|.*\.arcToPoint',
  full: true,
);
final RegExp _draws = pythonRegExp(r'\.arcToPoint\(|(?<!Clip)RRect\.\w+\(');
final RegExp _material = pythonRegExp(
  r'(?<!\w)(?<!pw\.)Material\((?![^()]*MaterialType\.transparency)',
);
final RegExp _comment = pythonRegExp(r'^\s*//.*$', multiLine: true);

/// Where the bracket opens that this place is in; -1 outside of all.
int _bracket(String text, int at) {
  var depth = 0;
  for (var place = at - 1; place >= 0; place--) {
    switch (text[place]) {
      case ')' || ']' || '}':
        depth++;
      case '(' || '[' || '{':
        if (depth == 0) return place;
        depth--;
    }
  }
  return -1;
}

/// The name of the call that the argument at this place belongs to, or
/// nothing.
String _callee(String text, int at) {
  final place = _bracket(text, at);
  if (place < 0 || text[place] != '(') return '';
  final before = text.substring(place < 80 ? 0 : place - 80, place);
  return _call.firstMatch(before)?[1] ?? '';
}

/// Where the box or the Row opens that makes the button at this place higher.
int? _givesHeight(String code, int start) {
  for (var at = start; ;) {
    final place = _bracket(code, at);
    if (place < 0) return null;
    final name = _callee(code, at);
    final own = _boxes.hasMatch(name)
        ? _height
        : (name == 'Row' ? _stretch : null);
    if (own != null &&
        own
            .allMatches(code, place)
            .any((m) => _bracket(code, m.start) == place)) {
      return place;
    }
    if (code[place] != '[' && !_handsOn.contains(name)) return null;
    at = place;
  }
}

/// Line and kind of each part that one Dart file of a Flutter app may not draw
/// by itself (kuhy, 2026-12-25: "ALL EXISTING AND NEW apps use ONLY components
/// that we just defined").
///
/// A drawing (CustomPaint) and a plain fill (ColoredBox) stay: a chart, a game
/// board. `pw.` is the pdf package: paper.
List<Look> dartLooks(String text) {
  // A comment line keeps its place, so offsets still give the line.
  final code = text.replaceAll(_comment, '');
  final draws = _draws.hasMatch(code);
  final found = <(int, String)>[
    for (final m in _calls.allMatches(code))
      (m.start, '${m[1]}: ${_gone[m[1]]}'),
    for (final (pattern, kind) in _lines)
      for (final m in pattern.allMatches(code)) (m.start, kind),
    for (final (control, argument) in _own)
      for (final m in argument.allMatches(code))
        if (_callee(code, m.start) case final name when control.hasMatch(name))
          (m.start, '`${m[1]}` of $name'),
    for (final m in _button.allMatches(code))
      if (_givesHeight(code, m.start) case final at?)
        (at, 'a button with a height of its own (every button has one size)'),
    for (final m in _radius.allMatches(code))
      // In a drawing, a radius in a variable is the drawing's.
      if (_callee(code, m.start) case final name
          when !_drawn.hasMatch(name) && !(draws && name.isEmpty))
        (m.start, _corner),
    for (final m in _material.allMatches(code))
      (m.start, 'Material: AppCard or AppPanel'),
  ];
  final line = lineCounter(code);
  return sortedLooks({for (final (at, kind) in found) (line(at), kind)});
}
