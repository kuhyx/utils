import 'package:python_compat/python_compat.dart';

final RegExp _space = RegExp('[$pythonSpaceClass]+');

/// Python's `text.split()`.
List<String> pythonSplit(String text) => [
  for (final part in text.split(_space))
    if (part.isNotEmpty) part,
];

/// `text.strip(chars)`, for characters of one UTF-16 unit.
String stripOf(String text, String chars) {
  var (from, to) = (0, text.length);
  while (from < to && chars.contains(text[from])) {
    from++;
  }
  while (to > from && chars.contains(text[to - 1])) {
    to--;
  }
  return text.substring(from, to);
}

/// How often a new line starts in this part of [text].
int newlines(String text, int from, int to) {
  var count = 0;
  for (var at = from; at < to; at++) {
    if (text.codeUnitAt(at) == 10) count++;
  }
  return count;
}
