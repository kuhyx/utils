import 'package:python_compat/src/text.dart';

const String _syntax = r'^$\.*+?()[]{}|/';
final RegExp _count = RegExp(r'\{(?:[0-9]+(?:,[0-9]*)?|,[0-9]+)\}');
final RegExp _named = RegExp(r'\?P<(\w+)>');
final RegExp _again = RegExp(r'\?P=(\w+)\)');
const String _w = '[$pythonWordClass]';
const Map<String, String> _outside = {
  'w': _w,
  'W': '[^$pythonWordClass]',
  's': '[$pythonSpaceClass]',
  'S': '[^$pythonSpaceClass]',
  'd': r'\p{Nd}',
  'D': r'\P{Nd}',
  'b': '(?:(?<=$_w)(?!$_w)|(?<!$_w)(?=$_w))',
  'B': '(?:(?<=$_w)(?=$_w)|(?<!$_w)(?!$_w))',
  'A': '^',
  'Z': r'$',
  'a': r'\x07',
};
const Map<String, String> _inside = {
  'w': pythonWordClass,
  's': pythonSpaceClass,
  'd': r'\p{Nd}',
  'D': r'\P{Nd}',
  'a': r'\x07',
  'b': r'\x08',
};
final RegExp _kept = RegExp('[0-9fnrtvxu]');

/// Python's `re.compile(pattern)` for text (not bytes).
///
/// `\w`, `\s`, `\d` and `\b` know all of Unicode, `.`, `^` and `$` know only
/// `\n` as the end of a line, and `$` also matches before a last `\n`. With
/// [full] it matches only a whole text, as `fullmatch` does. For `match` use
/// `matchAsPrefix`. Flags inside the pattern, `\S` or `\W` in a class and a
/// class that starts with `]` throw.
RegExp pythonRegExp(
  String pattern, {
  bool full = false,
  bool multiLine = false,
  bool dotAll = false,
  bool ignoreCase = false,
}) {
  final out = StringBuffer(full ? '^(?:' : '');
  var inClass = false;
  for (var at = 0; at < pattern.length; at++) {
    final char = pattern[at];
    if (char == r'\') {
      final next = pattern[++at];
      final known = (inClass ? _inside : _outside)[next];
      if (known != null) {
        out.write(known);
      } else if (_kept.hasMatch(next)) {
        out.write('\\$next');
      } else if (RegExp('[A-Za-z]').hasMatch(next)) {
        throw FormatException('no Dart twin of \\$next', pattern, at);
      } else {
        final needed = _syntax.contains(next) || next == r'\' || next == '-';
        out.write(needed && (inClass || next != '-') ? '\\$next' : next);
      }
      continue;
    }
    if (inClass) {
      if (char == ']') inClass = false;
      out.write(char == '[' ? r'\[' : char);
      continue;
    }
    switch (char) {
      case '[':
        inClass = true;
        final not = pattern.startsWith('^', at + 1);
        if (pattern.startsWith(']', at + (not ? 2 : 1))) {
          throw FormatException('a class that starts with ]', pattern, at);
        }
        out.write(not ? '[^' : '[');
        if (not) at++;
      case '.':
        out.write(dotAll ? '[^]' : r'[^\n]');
      case '^':
        out.write(multiLine ? r'(?:^|(?<=\n))' : '^');
      case r'$':
        out.write(multiLine ? r'(?=\n|$)' : r'(?=\n?$)');
      case '{':
        final count = _count.matchAsPrefix(pattern, at);
        out.write(count?[0]!.replaceFirst('{,', '{0,') ?? r'\{');
        if (count != null) at = count.end - 1;
      case '}' || ']':
        out.write('\\$char');
      case '(':
        final named = _named.matchAsPrefix(pattern, at + 1);
        final again = _again.matchAsPrefix(pattern, at + 1);
        if (named != null) {
          out.write('(?<${named[1]}>');
          at = named.end - 1;
        } else if (again != null) {
          out.write('\\k<${again[1]}>');
          at = again.end - 1;
        } else {
          out.write('(');
        }
      default:
        out.write(char);
    }
  }
  // Inside a surrogate pair `[^]` matches nothing, so `(?<![^])` would take
  // that place for the start; `^` and `$` without `multiLine` do not.
  if (full) out.write(r')$');
  return RegExp('$out', unicode: true, caseSensitive: !ignoreCase);
}
