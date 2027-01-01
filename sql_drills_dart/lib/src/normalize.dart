import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/model.dart';

final RegExp _right = RegExp('[$pythonSpaceClass]+\$');
final RegExp _left = RegExp('^[$pythonSpaceClass]+');

/// Python's `text.rstrip()`.
String stripRight(String text) => text.replaceFirst(_right, '');

/// Python's `text.lstrip()`.
String stripLeft(String text) => text.replaceFirst(_left, '');

/// The rows that the `mysql` client prints: cells between tabs.
Rows parseRows(String text) => [
  for (final line in pythonSplitLines(text)) line.split('\t'),
];

/// A row as the judge sees it: tabs are spaces, blanks at the end are gone.
String judgedLine(List<String> cells) =>
    stripRight(cells.join('\t').replaceAll('\t', ' '));

/// A grid that a person typed, without blanks and empty rows at the end.
Rows cleanGrid(Rows grid) {
  final rows = [
    for (final row in grid) [for (final cell in row) pythonStrip(cell)],
  ];
  while (rows.isNotEmpty && rows.last.every((cell) => cell.isEmpty)) {
    rows.removeLast();
  }
  return rows;
}

/// [expected] and [actual] row by row; only blanks at the end are forgiven.
Comparison compareRows(Rows expected, Rows actual) {
  final same =
      expected.length == actual.length &&
      expected.indexed.every(
        (row) => judgedLine(row.$2) == judgedLine(actual[row.$1]),
      );
  if (same) return const Comparison(match: true);
  return Comparison(
    match: false,
    cellDiff: _cellDiff(expected, actual),
    extraRows: _surplus(actual, expected),
    missingRows: _surplus(expected, actual),
  );
}

List<CellDiff> _cellDiff(Rows expected, Rows actual) {
  final found = <CellDiff>[];
  for (var row = 0; row < expected.length || row < actual.length; row++) {
    final wanted = _trimmed(expected.elementAtOrNull(row));
    final got = _trimmed(actual.elementAtOrNull(row));
    for (var at = 0; at < wanted.length || at < got.length; at++) {
      final (want, have) = (
        wanted.elementAtOrNull(at),
        got.elementAtOrNull(at),
      );
      if (want == have) continue;
      found.add((row: row, column: at, expected: want, actual: have));
    }
  }
  return found;
}

List<String> _trimmed(List<String>? cells) {
  final out = [...?cells?.map(stripRight)];
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out;
}

/// The rows of [left] that [right] does not have as often.
Rows _surplus(Rows left, Rows right) {
  final spare = <String, int>{};
  for (final row in right) {
    spare.update(judgedLine(row), (count) => count + 1, ifAbsent: () => 1);
  }
  return [
    for (final row in left)
      if (!_taken(spare, judgedLine(row))) row,
  ];
}

bool _taken(Map<String, int> spare, String line) {
  final count = spare[line] ?? 0;
  if (count > 0) spare[line] = count - 1;
  return count > 0;
}
