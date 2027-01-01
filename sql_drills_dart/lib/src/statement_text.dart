import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/entities.g.dart';
import 'package:sql_drills/src/model.dart';

final RegExp _breaks = pythonRegExp(
  r'</?(?:p|div|pre|li|ul|ol|br|h\d)\b[^>]*>',
  ignoreCase: true,
);
final RegExp _tags = pythonRegExp(r'</?[a-zA-Z][a-zA-Z0-9]*(?:\s[^<>]*)?/?>');
final RegExp _html = pythonRegExp(
  '</(?:p|pre|div|code|strong|li|ul)>',
  ignoreCase: true,
);
final RegExp _marks = RegExp(r'\*\*|`');
final RegExp _bars = RegExp(r'^\|+|\|+$');

final RegExp _reference = RegExp(
  r'&(#[0-9]+;?|#[xX][0-9a-fA-F]+;?|[^\t\n\f <&#;]{1,32};?)',
  unicode: true,
);
final Map<String, String> _named = {
  for (final entry in entityTable.trim().split(RegExp(r'\s')))
    entry.substring(0, entry.indexOf('=')): String.fromCharCodes([
      for (final code in entry.substring(entry.indexOf('=') + 1).split(','))
        int.parse(code, radix: 16),
    ]),
};
final Map<int, int> _odd = {
  for (final entry in oddReferences.trim().split(RegExp(r'\s')))
    int.parse(entry.split('=').first, radix: 16): int.parse(
      entry.split('=').last,
      radix: 16,
    ),
};

/// Python's `html.unescape(text)`.
String unescapeHtml(String text) => text.replaceAllMapped(_reference, (found) {
  final name = found[1]!;
  if (name.startsWith('#')) return _numbered(name);
  final whole = _named[name];
  if (whole != null) return whole;
  for (var end = name.length - 1; end > 1; end--) {
    final part = _named[name.substring(0, end)];
    if (part != null) return '$part${name.substring(end)}';
  }
  return '&$name';
});

String _numbered(String name) {
  final body = name.substring(1).replaceFirst(';', '');
  final code = body.startsWith(RegExp('[xX]'))
      ? int.tryParse(body.substring(1), radix: 16)
      : int.tryParse(body);
  if (code == null) return '\ufffd';
  final odd = _odd[code];
  if (odd != null) return String.fromCharCode(odd);
  if (code >= 0xd800 && code <= 0xdfff || code > 0x10ffff) return '\ufffd';
  return _noCharacter(code) ? '' : String.fromCharCode(code);
}

/// Control characters and the codes that Unicode never gives out.
bool _noCharacter(int code) =>
    code < 0x20 && !const [0x9, 0xa, 0xc, 0xd].contains(code) ||
    code >= 0x7f && code <= 0x9f ||
    code >= 0xfdd0 && code <= 0xfdef ||
    code & 0xfffe == 0xfffe;

/// Plain lines of a statement that was fetched as markdown or as HTML.
String plainStatement(String statement) {
  var text = statement;
  if (_html.hasMatch(statement)) {
    text = unescapeHtml(
      statement.replaceAll(_breaks, '\n').replaceAll(_tags, ''),
    );
  }
  text = text.replaceAll('\r', '').replaceAll('\u00a0', ' ');
  return pythonStrip(text.replaceAll(_marks, ''));
}

/// A table of a statement with its first line and the line after it.
typedef FoundTable = ({int start, int end, Grid grid});

/// Every table drawn with `+---+` and `| a |`; a ragged one is skipped.
List<FoundTable> findTables(List<String> lines) {
  final found = <FoundTable>[];
  int? start;
  for (final (at, raw) in [...lines, ''].indexed) {
    if (pythonStrip(raw).startsWith(RegExp('[+|]'))) {
      start ??= at;
    } else if (start != null) {
      final grid = _grid(lines.sublist(start, at).map(pythonStrip));
      if (grid != null) found.add((start: start, end: at, grid: grid));
      start = null;
    }
  }
  return found;
}

Grid? _grid(Iterable<String> block) {
  final data = [
    for (final line in block)
      if (!line.startsWith('+'))
        [
          for (final cell in line.replaceAll(_bars, '').split('|'))
            pythonStrip(cell),
        ],
  ];
  if (data.isEmpty || data.any((row) => row.length != data.first.length)) {
    return null;
  }
  return Grid(data.first, data.sublist(1));
}
