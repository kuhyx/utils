/// Python's `fnmatch(name, glob)` on Linux: `*` also takes slashes.
bool fnmatch(String name, String glob) => globPattern(glob).hasMatch(name);

/// The pattern of `fnmatch`, for a glob that meets many names.
RegExp globPattern(String glob) {
  final signs = glob.runes.map(String.fromCharCode).toList();
  final out = StringBuffer();
  var at = 0;
  while (at < signs.length) {
    final sign = signs[at++];
    if (sign == '*') {
      out.write('.*');
    } else if (sign == '?') {
      out.write('.');
    } else if (sign == '[') {
      var end = at;
      if (end < signs.length && signs[end] == '!') end++;
      if (end < signs.length && signs[end] == ']') end++;
      while (end < signs.length && signs[end] != ']') {
        end++;
      }
      if (end >= signs.length) {
        out.write(r'\[');
      } else {
        out.write(_set(signs.sublist(at, end)));
        at = end + 1;
      }
    } else {
      out.write(RegExp.escape(sign));
    }
  }
  return RegExp('^(?:$out)\$', dotAll: true, unicode: true);
}

/// The signs of `[a-c]` or `[!x]` as a pattern; a range that runs backwards
/// holds nothing.
String _set(List<String> signs) {
  final not = signs.first == '!';
  final given = not ? signs.sublist(1) : signs;
  final parts = StringBuffer();
  for (var i = 0; i < given.length; i++) {
    final from = given[i].runes.single;
    if (i + 2 < given.length && given[i + 1] == '-') {
      final to = given[i + 2].runes.single;
      if (from <= to) parts.write('${_hex(from)}-${_hex(to)}');
      i += 2;
    } else {
      parts.write(_hex(from));
    }
  }
  if (parts.isEmpty) return not ? '.' : '(?!)';
  return '[${not ? '^' : ''}$parts]';
}

String _hex(int rune) => '\\u{${rune.toRadixString(16)}}';
