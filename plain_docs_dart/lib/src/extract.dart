import 'package:python_compat/python_compat.dart';

/// What a code span becomes: one word that parses as a name in both languages.
const String placeholder = 'Bob';

// Python's `[^\W\d_]`.
const String _letter = r'[\p{L}\p{Nl}\p{No}]';
final RegExp _word = RegExp("$_letter+(?:'$_letter+)?", unicode: true);

const String _extension =
    'py|md|sh|json|yaml|yml|toml|ts|tsx|js|dart|txt|gd|html|css|lock|png|svg'
    '|pdf|csv|sql|rst|cfg|ini|conf|service|desktop|apk|zip|log|db';

String _code(Match match) => placeholder;

final List<(RegExp, String Function(Match))> _inline = [
  (pythonRegExp(r'!\[[^\]]*\]\([^)]*\)'), (m) => ''), // images
  (pythonRegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!), // links
  (pythonRegExp(r'\[([^\]]*)\]\[[^\]]*\]'), (m) => m[1]!), // reference links
  (pythonRegExp(r'`[^`\n]+`'), _code),
  (pythonRegExp(r'<?https?://[^\s>)]+>?'), _code),
  (pythonRegExp(r'<[^>\n]+>'), (m) => ' '), // html tags
  (pythonRegExp('(?<![\\w/])[~\\w.-]*[/\\w-]+\\.(?:$_extension)\\b'), _code),
  (pythonRegExp(r'(?<![\w])(?:~|\.{1,2})?/[\w./~-]+'), _code), // bare paths
  (
    pythonRegExp(r'(?<![\w*])(\*\*|__|\*|_)(?=\S)(.+?)(?<=\S)\1(?![\w*])'),
    (m) => m[2]!, // emphasis
  ),
];
final RegExp _sentenceEnd = pythonRegExp(
  r'(?<=[.!?])\s+(?=["(\[*_A-ZĄĆĘŁŃÓŚŹŻ0-9]|'
  '$placeholder)',
);
// A block closes only on the same sign, at least as long, with nothing after.
final RegExp _codeFence = pythonRegExp(r'\s*(`{3,}|~{3,})(.*)$');
final RegExp _codeComment = pythonRegExp(r'(?:^|\s)(?:#|//|--)\s+(.*)$');
final RegExp _heading = pythonRegExp(r'#{1,6}\s');
final RegExp _headingSigns = pythonRegExp(r'^#+\s*');
final RegExp _listItem = pythonRegExp(r'([-*+]|\d+[.)])\s+');
final RegExp _tableRule = pythonRegExp(r'^\|?[\s:|-]+\|?$');
final RegExp _underline = pythonRegExp(r'''^([=\-~^"'`#*+])\1{2,}$''');
final RegExp _frontMatter = pythonRegExp(r'^---\n.*?\n---\n', dotAll: true);
final RegExp _htmlComment = pythonRegExp('<!--.*?-->', dotAll: true);

/// The words of [text]; `don't` is one.
Iterable<String> wordsOf(String text) =>
    _word.allMatches(text).map((m) => m[0]!);

/// A sentence, heading, table cell or code comment, and the lines it is on.
class Unit {
  /// Lines [line] to [end] of the file hold [text].
  const Unit(this.kind, this.text, this.line, [int? end]) : end = end ?? line;

  /// What it is, in words.
  final String kind;

  /// The prose, without marks.
  final String text;

  /// The first line, from 1.
  final int line;

  /// The last line.
  final int end;

  /// Whether one of its lines is in [lines].
  bool touches(Set<int> lines) {
    for (var number = line; number <= end; number++) {
      if (lines.contains(number)) return true;
    }
    return false;
  }
}

/// [line] without marks; code, links and paths become [placeholder].
String cleanInline(String line) {
  var out = line.replaceAll(RegExp('[’‘]'), "'");
  for (final (pattern, put) in _inline) {
    out = out.replaceAllMapped(pattern, put);
  }
  return out;
}

String _trim(String text, String signs, {bool left = true, bool right = true}) {
  var (start, end) = (0, text.length);
  while (left && start < end && signs.contains(text[start])) {
    start++;
  }
  while (right && start < end && signs.contains(text[end - 1])) {
    end--;
  }
  return text.substring(start, end);
}

class _Reader {
  final List<Unit> units = [];
  final List<String> _paragraph = [];
  int _first = 0;
  int _last = 0;

  void add(String kind, String text, int line, [int? end]) {
    // Only code is no prose.
    if (wordsOf(text).any((word) => word != placeholder)) {
      units.add(Unit(kind, pythonStrip(text), line, end));
    }
  }

  // A sentence keeps the lines of its whole paragraph, so a change to one of
  // them checks each sentence again.
  void flush() {
    for (final part in _paragraph.join(' ').split(_sentenceEnd)) {
      add('sentence', part, _first, _last);
    }
    _paragraph.clear();
  }

  void _push(String text, int line) {
    if (_paragraph.isEmpty) _first = line;
    _last = line;
    _paragraph.add(text);
  }

  void prose(String raw, int number) {
    final text = pythonStrip(cleanInline(raw));
    if (text.isEmpty || _underline.hasMatch(text)) {
      flush();
    } else if (_heading.matchAsPrefix(text) != null) {
      flush();
      final bare = text.replaceFirst(_headingSigns, '');
      add('heading', _trim(bare, '#', left: false), number);
    } else if (text.startsWith('|')) {
      flush();
      if (_tableRule.hasMatch(text)) return;
      for (final cell in _trim(text, '|').split('|')) {
        add('table cell', cell, number);
      }
    } else if (_listItem.matchAsPrefix(text) case final item?) {
      flush();
      _push(text.substring(item.end), number);
    } else if (text.startsWith('>')) {
      _push(_trim(text, '> ', right: false), number);
    } else {
      _push(text, number);
    }
  }
}

String _blank(Match match) => '\n' * '\n'.allMatches(match[0]!).length;

/// All prose of the Markdown or reST text [text], in order.
List<Unit> unitsOf(String text) {
  final body = text
      .replaceFirstMapped(_frontMatter, _blank)
      .replaceAllMapped(_htmlComment, _blank);
  final reader = _Reader();
  String? open;
  for (final (index, raw) in pythonSplitLines(body).indexed) {
    final fence = _codeFence.matchAsPrefix(raw);
    final (run, rest) = (fence?[1] ?? '', fence?[2] ?? '');
    if (open == null) {
      if (fence != null && !(run.startsWith('`') && rest.contains('`'))) {
        reader.flush();
        open = run;
      } else {
        reader.prose(raw, index + 1);
      }
    } else if (run.startsWith(open) && pythonStrip(rest).isEmpty) {
      open = null;
    } else if (_codeComment.firstMatch(raw) case final comment?) {
      reader.add('code comment', cleanInline(comment[1]!), index + 1);
    }
  }
  reader.flush();
  return reader.units;
}
