const Map<String, String> _classes = {
  'alnum': r'\p{L}\p{N}',
  'alpha': r'\p{L}',
  'blank': r' \t',
  'cntrl': r'\p{Cc}',
  'digit': '0-9',
  'lower': r'\p{Ll}',
  'punct': r'!-\/:-@\[-`\{-~',
  'space': r'\s',
  'upper': r'\p{Lu}',
  'xdigit': '0-9A-Fa-f',
};

/// Whether `case $name in $glob)` of bash takes [name]: `*` and `?` take
/// slashes too, and a backslash quotes the next sign.
bool shellGlob(String name, String glob) {
  final signs = [for (final rune in glob.runes) String.fromCharCode(rune)];
  final out = StringBuffer();
  var at = 0;
  while (at < signs.length) {
    final sign = signs[at++];
    switch (sign) {
      case '*':
        out.write('.*');
      case '?':
        out.write('.');
      case r'\' when at < signs.length:
        out.write(_literal(signs[at++]));
      case '[':
        final set = _set(signs, at);
        out.write(set?.pattern ?? r'\[');
        at = set?.end ?? at;
      default:
        out.write(_literal(sign));
    }
  }
  return RegExp('^(?:$out)\$', dotAll: true, unicode: true).hasMatch(name);
}

/// The set after the `[` before [from], or null when no `]` ends it.
({String pattern, int end})? _set(List<String> signs, int from) {
  var at = from;
  final not = at < signs.length && (signs[at] == '!' || signs[at] == '^');
  if (not) at++;
  final parts = StringBuffer();
  final first = at;
  while (at < signs.length) {
    if (signs[at] == ']' && at > first) {
      final pattern = parts.isEmpty
          ? (not ? '.' : '(?!)')
          : '[${not ? '^' : ''}$parts]';
      return (pattern: pattern, end: at + 1);
    }
    if (_className(signs, at) case final name?) {
      parts.write(_classes[name] ?? '');
      at += name.length + 4;
      continue;
    }
    final start = _member(signs, at);
    if (start == null) return null;
    at = start.end;
    final isRange =
        at + 1 < signs.length && signs[at] == '-' && signs[at + 1] != ']';
    if (!isRange) {
      parts.write(_literal(start.sign));
      continue;
    }
    final stop = _member(signs, at + 1);
    if (stop == null) return null;
    at = stop.end;
    // A range that runs backwards holds nothing.
    if (start.sign.runes.single <= stop.sign.runes.single) {
      parts.write('${_literal(start.sign)}-${_literal(stop.sign)}');
    }
  }
  return null;
}

/// The name in `[:name:]` at [at].
String? _className(List<String> signs, int at) =>
    RegExp(r'^\[:([a-z]+):\]').firstMatch(signs.skip(at).join())?.group(1);

({String sign, int end})? _member(List<String> signs, int at) {
  if (signs[at] != r'\') return (sign: signs[at], end: at + 1);
  if (at + 1 >= signs.length) return null;
  return (sign: signs[at + 1], end: at + 2);
}

String _literal(String sign) => '\\u{${sign.runes.single.toRadixString(16)}}';
