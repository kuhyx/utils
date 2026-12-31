import 'package:python_compat/python_compat.dart';

/// A line, and what is wrong there.
typedef Look = (int, String);

/// The order of `sorted(looks)`.
List<Look> sortedLooks(Iterable<Look> looks) => looks.toList()
  ..sort(
    (a, b) =>
        a.$1 != b.$1 ? a.$1.compareTo(b.$1) : compareByCodePoint(a.$2, b.$2),
  );

/// Gives the line, from 1, of a place in [text].
int Function(int at) lineCounter(String text) {
  final ends = [
    for (var at = text.indexOf('\n'); at >= 0; at = text.indexOf('\n', at + 1))
      at,
  ];
  return (at) {
    var (low, high) = (0, ends.length);
    while (low < high) {
      final middle = (low + high) >> 1;
      ends[middle] < at ? low = middle + 1 : high = middle;
    }
    return low + 1;
  };
}
