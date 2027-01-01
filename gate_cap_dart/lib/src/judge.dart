/// What the output of a run that the time limit ended says.
enum Verdict {
  /// A test failed before the time was up.
  failed,

  /// At least one test passed and none failed.
  passed,

  /// No test came to its end.
  nothing,
}

const String _left = r'(?:^|[^\p{L}\p{N}_])';
const String _right = r'(?:[^\p{L}\p{N}_]|$)';

/// flutter "+3 -1:", vitest/bats/go "FAIL" "not ok", a pytest progress line
/// with F or E.
final RegExp _failed = RegExp(
  r'(?:^|\s)\+[0-9]+( ~[0-9]+)? -[0-9]+:'
  '|${_left}FAIL(?:ED|URES?)?$_right'
  '|^not ok '
  r'|^[.sxXFE]*[FE][.sxXFE]*(?: +\[ *[0-9]+%\])?$',
  unicode: true,
);

/// The same runners, with at least one test that passed.
final RegExp _passed = RegExp(
  r'(?:^|\s)\+[1-9][0-9]*(?: ~[0-9]+)?:'
  '|$_left(?:PASS|[1-9][0-9]* passed)$_right'
  '|^ok '
  r'|^[.sxX]*\.[.sxX]*(?: +\[ *[0-9]+%\])?$'
  '|✓',
  unicode: true,
);

final RegExp _loading = RegExp(r'loading .*\[E\]');

/// The lines of [log]. A progress line is redrawn with \r: each state becomes
/// a line of its own.
List<String> _linesOf(String log) {
  final lines = log.replaceAll('\r', '\n').split('\n');
  return lines.last.isEmpty ? (lines..removeLast()) : lines;
}

/// The last [count] lines of [log], as `tail` prints them.
String lastLines(String log, int count) {
  final lines = _linesOf(log);
  final kept = lines.skip(lines.length > count ? lines.length - count : 0);
  final text = kept.join('\n');
  final ended = log.endsWith('\n') || log.endsWith('\r');
  return ended ? '$text\n' : text;
}

/// The lines up to the first test that only the time limit ended. Flutter
/// counts a test it was running as failed ("did not complete"), and also a
/// file it was loading: "loading x_test.dart", then "Cannot close sink". A
/// file that does not compile says "Failed to load" there, and stays a failure.
List<String> _beforeTheStop(List<String> lines) {
  for (final (i, line) in lines.indexed) {
    if (line.contains(' did not complete [E]')) return lines.sublist(0, i);
    if (i > 0 &&
        line.contains('Cannot close sink while adding stream') &&
        _loading.hasMatch(lines[i - 1])) {
      return lines.sublist(0, i - 1);
    }
  }
  return lines;
}

/// Says what [log], the output of a run that was stopped, is worth.
Verdict judge(String log) {
  final lines = _linesOf(log);
  if (_beforeTheStop(lines).any(_failed.hasMatch)) return Verdict.failed;
  return lines.any(_passed.hasMatch) ? Verdict.passed : Verdict.nothing;
}
