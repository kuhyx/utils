import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/one_word_code.dart';
import 'package:repo_contract/src/one_word_count.dart';
import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/parser.dart';

final RegExp _toolkit = pythonRegExp(
  r'^\s*(?:import|from)\s+(?:tkinter|customtkinter|PyQt\d|PySide\d|gi\b'
  '|textual|gatelock)',
  multiLine: true,
);

/// Drawing with it; a module that only takes a window's type reports to a log
/// or a caller.
final RegExp _draws = pythonRegExp(
  r'\b(?:\w*(?:Label|Button|Toplevel|Entry|Text|Canvas|Menu|Window|Dialog'
  r'|Widget|Tk|Static|LabelFrame)|create_text|messagebox\.\w+|configure'
  r'|setText)\(|\btext\s*=',
);

/// Python names for what goes to a log, an exception or an agent, though a
/// widget may use the same word.
const Set<String> _aside = {
  'msg', 'detail', 'details', 'summary', 'note', 'description', 'help', //
  'doc', 'error', 'err', 'commit_message',
};

/// Patterns and date formats, never shown as they are.
final RegExp _pattern = pythonRegExp(r'^(?:re\.\w+|(?:.*\.)?str[fp]time)$');

/// The text of a literal, an f-string, or two of them added; live parts are
/// [hole].
String? _text(PyNode node) {
  String orHole(String? text) => text == null || text.isEmpty ? hole : text;
  switch (node.kind) {
    case 'Constant':
      return node.text;
    case 'JoinedStr':
      return node.children.map((part) => orHole(_text(part))).join();
    case 'BinOp' when node.name == '+':
      final (left, right) = (_text(node.children[0]), _text(node.children[1]));
      return left == null && right == null
          ? null
          : orHole(left) + orHole(right);
  }
  return null;
}

/// `a.b` for a name or its attribute; the first part may be any expression.
String _dotted(PyNode node) {
  final names = <String>[];
  var at = node;
  for (; at.kind == 'Attribute'; at = at.children.single) {
    names.add(at.name);
  }
  if (at.kind == 'Name') names.add(at.name);
  return names.reversed.join('.');
}

/// `a.b`, and not `a().b`.
bool _onlyNames(PyNode node) =>
    node.kind == 'Name' ||
    (node.kind == 'Attribute' && _onlyNames(node.children.single));

/// `("DejaVu Sans", 12, "bold")`.
bool _font(PyNode tuple) =>
    tuple.children[0].kind == 'Constant' &&
    tuple.children[1].name == 'int' &&
    tuple.children[1].kind == 'Constant';

/// Names of texts that go into an exception: `raise ValueError(message)`.
Set<String> _raisedIn(PyNode tree) => {
  for (final node in tree.all)
    if (node.kind == 'Raise' && node.children.firstOrNull?.kind == 'Call')
      for (final part in node.children.first.children.skip(1))
        if (part.kind == 'Name') part.name,
};

/// Walks a module and keeps what a screen shows.
class _Reader {
  _Reader(this._page, this._raised, {required this.ui});

  final bool ui;
  final Page _page;
  final Set<String> _raised;
  final List<Shown> out = [];

  /// Takes the texts under [node]. [painted]: would a bare text here be on the
  /// screen?
  void read(PyNode node, {required bool painted}) {
    if (_text(node) case final text?) {
      if (text.contains('</')) {
        for (final hit in _page('>$text<')) {
          out.add((line: node.line + hit.line - 1, text: hit.text));
        }
      } else if (painted) {
        out.add((line: node.line, text: text.replaceAll('\n', ' ')));
      }
      return;
    }
    final parts = node.children;
    switch (node.kind) {
      case 'Raise' ||
          'Assert' ||
          'Compare' ||
          'Subscript' ||
          'Import' //
          ||
          'ImportFrom':
        return;
      case 'Expr' when parts.single.kind == 'Constant':
        return; // A docstring.
      case 'Call':
        _call(node);
      case 'Assign':
        _assign(parts.first, parts.last);
      case 'AnnAssign':
        if (parts.length == 3) _assign(parts.first, parts.last);
      case 'Dict':
        for (final (i, value) in node.values.indexed) {
          final key = node.keys[i];
          final name = key?.kind == 'Constant' ? key?.text ?? '' : '';
          read(value, painted: name.isEmpty ? painted : _argument(name));
        }
      case 'Tuple' when parts.length > 1 && _font(node):
        return;
      case 'List' || 'Tuple'
          when parts.isNotEmpty && _text(parts.first) == 'notify-send':
        for (final part in parts.skip(1)) {
          final text = _text(part) ?? '';
          read(part, painted: text.isNotEmpty && !text.startsWith('-'));
        }
      case 'Return':
        if (parts.isNotEmpty) read(parts.single, painted: ui);
      case 'IfExp':
        read(parts[1], painted: painted);
        read(parts[2], painted: painted);
      default:
        final kept =
            painted &&
            const {
              'List', 'Tuple', 'BoolOp', 'Starred', 'BinOp', //
            }.contains(node.kind);
        for (final part in parts) {
          read(part, painted: kept);
        }
    }
  }

  void _assign(PyNode goal, PyNode value) {
    final named = goal.kind == 'Name' || goal.kind == 'Attribute';
    final name = named ? goal.name : '';
    final raised = _raised.contains(name);
    final hidden =
        _aside.contains(name) ||
        starts(unseen, name.toLowerCase()) ||
        (named && _onlyNames(goal) && starts(unseen, _dotted(goal)));
    read(value, painted: !raised && (starts(fields, name) || (ui && !hidden)));
  }

  bool _argument(String name) =>
      !spoken.hasMatch(name) &&
      !_aside.contains(name) &&
      (starts(painted, name) || (ui && !starts(unseen, name)));

  void _call(PyNode node) {
    final name = _dotted(node.children.first);
    if (starts(_pattern, name)) return;
    final quiet = starts(silent, name) || spoken.hasMatch(name);
    read(node.children.first, painted: false);
    for (final part in node.children.skip(1)) {
      if (part.kind == 'keyword') {
        read(part.children.single, painted: !quiet && _argument(part.name));
      } else {
        read(part, painted: !quiet && (ui || starts(builders, name)));
      }
    }
  }
}

/// Every text a Python file paints: Tk, Qt and GTK windows, `notify-send`, and
/// HTML made in code. A file that does not parse has none.
List<Shown> pythonTexts(String src, Page page) {
  final PyNode tree;
  try {
    tree = parsePython(src);
  } on PySyntaxError {
    return const [];
  }
  final ui = _toolkit.hasMatch(src) && _draws.hasMatch(src);
  final reader = _Reader(page, _raisedIn(tree), ui: ui)
    ..read(tree, painted: false);
  return reader.out;
}
