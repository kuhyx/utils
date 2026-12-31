import 'package:repo_contract/src/python/escapes.dart';
import 'package:repo_contract/src/python/node.dart';

/// What a [PyToken] is.
enum PyKind {
  /// A name.
  name,

  /// A word that can never be a name.
  keyword,

  /// A number; its type is int or other.
  number,

  /// A plain literal; its type is str or bytes.
  string,

  /// A sign.
  op,

  /// The end of a line of code.
  newline,

  /// A block starts.
  indent,

  /// A block ends.
  dedent,

  /// The opening quote of an f-string.
  begin,

  /// Text in an f-string.
  middle,

  /// The code of a `{field=}`.
  source,

  /// The closing quote of an f-string.
  finish,

  /// The end of the file.
  end,
}

/// A word of Python source.
typedef PyToken = ({PyKind kind, String text, String type, int line});

/// Words that can never be a name.
final Set<String> pythonKeywords =
    'False None True and as assert async await break class continue def del '
            'elif else except finally for from global if import in is lambda '
            'nonlocal not or pass raise return try while with yield'
        .split(' ')
        .toSet();

final RegExp _name = RegExp(
  r'[_\p{XID_Start}][\p{XID_Continue}]*',
  unicode: true,
);
final RegExp _wordish = RegExp(r'[A-Za-z0-9_\u0080-\u{10ffff}]', unicode: true);
final RegExp _prefix = RegExp(
  '(?:[rR][bBfFtT]?|[bBfFtT][rR]?|[uU])?("""|\'\'\'|"|\')',
);
final RegExp _number = RegExp(
  '0[xX](?:_?[0-9a-fA-F])+|0[oO](?:_?[0-7])+|0[bB](?:_?[01])+'
  r'|(?:(?:\d(?:_?\d)*)?\.\d(?:_?\d)*|\d(?:_?\d)*\.?)'
  r'(?:[eE][+-]?\d(?:_?\d)*)?[jJ]?',
);
final RegExp _badZeros = RegExp(r'^0[0_]*[1-9][\d_]*$');
final RegExp _whole = RegExp(r'^(?:\d[\d_]*|0[xXoObB].*)$');
final RegExp _afterNumber = RegExp('and|else|for|i[fns]|or|not');
final RegExp _op = RegExp(
  r'\*\*=|//=|>>=|<<=|\.\.\.|\*\*|//|>>|<<|<=|>=|==|!=|->|\+=|-=|\*=|/=|%='
  r'|&=|\|=|\^=|@=|:=|[-+*/%@&|^~<>()\[\]{},:.;=]',
);
const Map<String, String> _pairs = {')': '(', ']': '[', '}': '{'};

/// Splits Python source into words, as Python's own tokenizer does.
class PyTokens {
  /// Gets ready to split [source].
  PyTokens(String source)
    : _src = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  final String _src;
  final List<PyToken> _out = [];
  final List<String> _open = [];
  var _at = 0;
  var _line = 1;

  Never _fail(String why) => throw PySyntaxError(why, _line);

  String get _char => _at < _src.length ? _src[_at] : '';

  void _add(PyKind kind, String text, [String type = '', int? line]) =>
      _out.add((kind: kind, text: text, type: type, line: line ?? _line));

  /// Every word of the source.
  List<PyToken> read() {
    if (_src.contains('\x00')) _fail('null bytes');
    final indents = [(0, 0)];
    while (_at < _src.length) {
      final (column, tabless) = _margin();
      if (_at >= _src.length) break;
      if (_char == '#' || _char == '\n') {
        _skipComment();
        _at++;
        _line++;
        continue;
      }
      if (column > indents.last.$1) {
        if (tabless <= indents.last.$2) _fail('tabs and spaces');
        if (indents.length >= 100) _fail('too many levels of indentation');
        indents.add((column, tabless));
        _add(PyKind.indent, '');
      }
      while (column < indents.last.$1) {
        indents.removeLast();
        _add(PyKind.dedent, '');
        if (column > indents.last.$1) _fail('unindent matches no level');
      }
      if (tabless != indents.last.$2) _fail('tabs and spaces');
      _code(null);
      _add(PyKind.newline, '');
      if (_at < _src.length) {
        _at++;
        _line++;
      }
    }
    for (; indents.length > 1; indents.removeLast()) {
      _add(PyKind.dedent, '');
    }
    _add(PyKind.end, '');
    return _out;
  }

  void _skipComment() {
    if (_char != '#') return;
    final end = _src.indexOf('\n', _at);
    _at = end < 0 ? _src.length : end;
  }

  /// Steps over a backslash at the end of a line.
  void _join() {
    if (!_src.startsWith('\\\n', _at) || _at + 2 >= _src.length) {
      _fail('unexpected character after line continuation');
    }
    _at += 2;
    _line++;
  }

  /// The width of the space a line starts with, with tabs of 8 and of 1.
  (int, int) _margin() {
    var (column, tabless, joined) = (0, 0, 0);
    while (true) {
      switch (_char) {
        case ' ':
          column++;
          tabless++;
          _at++;
        case '\t':
          column = (column ~/ 8 + 1) * 8;
          tabless++;
          _at++;
        case '\f':
          column = tabless = 0;
          _at++;
        case r'\':
          if (joined == 0) joined = column;
          _join();
        default:
          return joined > 0 ? (joined, joined) : (column, tabless);
      }
    }
  }

  /// Reads up to the end of the line; in a [field] of an f-string, up to the
  /// sign that ends its code.
  void _code(int? field) {
    while (true) {
      final char = _char;
      if (char.isEmpty) {
        if (_open.isNotEmpty) _fail("'${_open.last}' was never closed");
        return;
      }
      if (char == '\n') {
        if (_open.isEmpty) return;
        _at++;
        _line++;
      } else if (char == ' ' || char == '\t' || char == '\f') {
        _at++;
      } else if (char == '#') {
        _skipComment();
      } else if (char == r'\') {
        _join();
      } else if (field != null &&
          _open.length == field &&
          (char == '}' ||
              char == ':' ||
              (char == '!' && !_src.startsWith('!=', _at)))) {
        return;
      } else {
        _word(char);
      }
    }
  }

  void _word(String char) {
    if (_prefix.matchAsPrefix(_src, _at) case final match?) {
      _string(match[0]!, match[1]!);
    } else if (_number.matchAsPrefix(_src, _at) case final match?) {
      final text = match[0]!;
      _at = match.end;
      if (_badZeros.hasMatch(text) ||
          (_wordish.matchAsPrefix(_src, _at) != null &&
              _afterNumber.matchAsPrefix(_src, _at) == null)) {
        _fail('invalid number');
      }
      _add(PyKind.number, text, _whole.hasMatch(text) ? 'int' : 'other');
    } else if (_name.matchAsPrefix(_src, _at) case final match?) {
      final text = match[0]!;
      _at = match.end;
      if (_wordish.matchAsPrefix(_src, _at) != null) _fail('invalid character');
      _add(pythonKeywords.contains(text) ? PyKind.keyword : PyKind.name, text);
    } else if (_op.matchAsPrefix(_src, _at) case final match?) {
      final text = match[0]!;
      _at = match.end;
      if ('([{'.contains(text)) {
        if (_open.length >= 200) _fail('too many nested parentheses');
        _open.add(text);
      } else if (_pairs[text] case final pair?) {
        if (_open.isEmpty || _open.removeLast() != pair) {
          _fail("unmatched '$text'");
        }
      }
      _add(PyKind.op, text);
    } else {
      _fail("invalid character '$char'");
    }
  }

  void _string(String opening, String quote) {
    final type = opening
        .substring(0, opening.length - quote.length)
        .toLowerCase();
    final start = _line;
    _at += opening.length;
    final raw = type.contains('r');
    if (type.contains('f') || type.contains('t')) {
      _add(PyKind.begin, '', type);
      _pieces(quote, raw: raw, spec: false);
      _at += quote.length;
      _add(PyKind.finish, '');
      return;
    }
    final from = _at;
    while (_at >= _src.length || !_src.startsWith(quote, _at)) {
      if (_at >= _src.length || (_char == '\n' && quote.length == 1)) {
        _fail('unterminated string literal');
      }
      if (_char == r'\') _at++;
      if (_char == '\n') _line++;
      _at++;
    }
    var text = _src.substring(from, _at);
    _at += quote.length;
    final bytes = type.contains('b');
    if (bytes && text.codeUnits.any((unit) => unit > 127)) {
      _fail('bytes can only contain ASCII literal characters');
    }
    if (!raw) text = unescaped(text, start, bytes: bytes);
    _add(PyKind.string, text, bytes ? 'bytes' : 'str', start);
  }

  /// The text and the fields of an f-string up to its [quote], or up to the
  /// `}` that ends a format [spec].
  void _pieces(String quote, {required bool raw, required bool spec}) {
    var piece = StringBuffer();
    void flush() {
      if (piece.isEmpty) return;
      _add(PyKind.middle, raw ? '$piece' : _unescapedPiece('$piece'));
      piece = StringBuffer();
    }

    // Python reads `{{` as text again after a field in the format spec.
    var doubles = !spec;
    while (true) {
      final char = _char;
      if (_src.startsWith(quote, _at)) {
        if (spec) _fail("f-string: expecting '}'");
        flush();
        return;
      }
      if (char.isEmpty || (char == '\n' && quote.length == 1)) {
        _fail('unterminated f-string literal');
      }
      final next = _at + 1 < _src.length ? _src[_at + 1] : '';
      if (char == r'\' && next != '{' && next != '}') {
        if (next.isEmpty) _fail('unterminated f-string literal');
        if (next == '\n') _line++;
        _at += 2;
        piece.write('$char$next');
        if (next == 'N' && !raw && _char == '{') {
          final end = _src.indexOf('}', _at);
          if (end < 0) _fail(r'malformed \N character escape');
          piece.write(_src.substring(_at, end + 1));
          _at = end + 1;
        }
      } else if (next == char &&
          (char == '{' && doubles || char == '}' && !spec)) {
        piece.write(char);
        _at += 2;
      } else if (char == '{') {
        flush();
        _field(quote, raw: raw);
        doubles = true;
      } else if (char == '}') {
        if (!spec) _fail("f-string: single '}' is not allowed");
        flush();
        return;
      } else {
        if (char == '\n') _line++;
        piece.write(char == r'\' && !raw ? r'\\' : char);
        _at++;
      }
    }
  }

  String _unescapedPiece(String piece) => unescaped(piece, _line);

  void _field(String quote, {required bool raw}) {
    if (_open.length >= 150) _fail('f-string: too many nested expressions');
    _add(PyKind.op, '{');
    _open.add('{');
    final from = ++_at;
    _code(_open.length);
    final last = _out.last;
    if (last.kind == PyKind.op && last.text == '=') {
      final code = _src.substring(from, _at);
      _add(PyKind.source, code.contains('#') ? _uncommented(code) : code);
    }
    if (_char == '!') {
      _at++;
      _add(PyKind.op, '!');
      final kind = _name.matchAsPrefix(_src, _at)?[0] ?? '';
      if (!const {'s', 'r', 'a'}.contains(kind)) {
        _fail('f-string: invalid conversion character');
      }
      _at++;
      _add(PyKind.name, kind);
      _code(_open.length);
    }
    if (_char == ':') {
      _at++;
      _add(PyKind.op, ':');
      _pieces(quote, raw: raw, spec: true);
    }
    if (_char != '}') _fail("f-string: expecting '}'");
    _at++;
    _open.removeLast();
    _add(PyKind.op, '}');
  }

  /// [code] without its comments; a `#` in a string stays.
  static String _uncommented(String code) => code.replaceAllMapped(
    RegExp('"[^"]*"|\'[^\']*\'|#[^\n]*'),
    (match) => match[0]!.startsWith('#') ? '' : match[0]!,
  );
}
