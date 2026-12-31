import 'dart:convert';
import 'dart:io';

/// The inside of a regex class for what Python's `\s` matches; Dart's `\s`
/// differs on U+001C to U+001F, U+0085 and the byte order mark.
const String pythonSpaceClass =
    r'\t-\r\x1c-\x20\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000';

/// The inside of a regex class for what Python's `\w` matches. The regex needs
/// `unicode: true`; Dart's own `\w` knows ASCII only.
const String pythonWordClass = r'\p{L}\p{N}_';

final RegExp _lineEnd = RegExp(r'\r\n|[\n\r\x0b\x0c\x1c-\x1e\x85\u2028\u2029]');
final RegExp _newline = RegExp(r'\r\n?');

/// Python's `text.splitlines()`.
List<String> pythonSplitLines(String text) {
  final lines = text.split(_lineEnd);
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// Python's `Path(path).read_text(encoding="utf-8")`.
///
/// Null when the file cannot be read or is not UTF-8. A byte order mark stays,
/// and every line ends in `\n`.
String? pythonReadText(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final text = utf8.decode(bytes);
    // The decoder drops one mark at the start; Python keeps it.
    final marked =
        bytes.length > 2 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf;
    return '${marked ? '\ufeff' : ''}$text'.replaceAll(_newline, '\n');
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// Order of Python's `sorted`: by code point; Dart's goes by UTF-16 unit.
int compareByCodePoint(String a, String b) {
  final (left, right) = (a.runes.iterator, b.runes.iterator);
  while (true) {
    final (more, other) = (left.moveNext(), right.moveNext());
    if (!more || !other) return more ? 1 : (other ? -1 : 0);
    if (left.current != right.current) return left.current - right.current;
  }
}
