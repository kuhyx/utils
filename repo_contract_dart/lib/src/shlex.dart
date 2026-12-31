/// Python's `shlex.split(text)`; null where it raises `ValueError`.
List<String>? shellSplit(String text) {
  final words = <String>[];
  StringBuffer? word;
  var at = 0;
  while (at < text.length) {
    final char = text[at++];
    switch (char) {
      case ' ' || '\t' || '\r' || '\n':
        if (word != null) words.add('$word');
        word = null;
      case r'\':
        if (at == text.length) return null;
        (word ??= StringBuffer()).write(text[at++]);
      case "'":
        final end = text.indexOf("'", at);
        if (end < 0) return null;
        (word ??= StringBuffer()).write(text.substring(at, end));
        at = end + 1;
      case '"':
        word ??= StringBuffer();
        while (true) {
          if (at >= text.length) return null;
          final inner = text[at++];
          if (inner == '"') break;
          if (inner != r'\') {
            word.write(inner);
            continue;
          }
          if (at == text.length) return null;
          final next = text[at++];
          // Only these two are escaped inside double quotes.
          word.write(next == '"' || next == r'\' ? next : '\\$next');
        }
      default:
        (word ??= StringBuffer()).write(char);
    }
  }
  if (word != null) words.add('$word');
  return words;
}
