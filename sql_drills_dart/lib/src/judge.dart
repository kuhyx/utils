import 'package:sql_drills/src/canon.dart';
import 'package:sql_drills/src/dialect.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/problem.dart';

/// How a statement marks columns and rows that it leaves out.
const String _elided = '...';

/// What was [done] as a result; [rows] stand in for its own.
RunResult resultOf(
  Executed done, {
  required Rows expected,
  required Comparison comparison,
  Rows? rows,
  String? remark,
}) => RunResult(
  ok: done.ok,
  error: done.error,
  columns: done.columns,
  rows: rows ?? done.rows,
  expectedRows: expected,
  comparison: comparison,
  remark: remark,
);

/// Compares a run with the output of [example].
///
/// Columns that the statement leaves out (`...`) are not compared, and of
/// left-out rows only the listed ones must be there.
RunResult judge(
  Executed done,
  Example example,
  Dialect dialect, {
  required bool ordered,
}) {
  final grid = example.expected;
  if (!done.ok) {
    return resultOf(
      done,
      expected: grid.rows,
      comparison: const Comparison(match: false),
    );
  }
  final kept = [
    for (final (at, name) in grid.columns.indexed)
      if (name != _elided) at,
  ];
  var wanted = [
    for (final row in grid.rows)
      if (row.any((cell) => cell != _elided)) row,
  ];
  var got = done.rows;
  final sample = wanted.length != grid.rows.length;
  final fewer = kept.length != grid.columns.length;
  if (fewer) {
    wanted = _picked(wanted, kept);
    got = _picked(
      got,
      _places(done.columns, [for (final at in kept) grid.columns[at]]),
    );
  }
  return resultOf(
    done,
    expected: grid.rows,
    comparison: compareResults(
      wanted,
      got,
      dialect,
      ordered: ordered && !sample,
      subset: sample,
    ),
    remark: [
      if (fewer)
        'output has elided columns (...): compared the listed ones by name',
      if (sample)
        'output has elided rows (...): the listed rows must be present',
    ].join('; ').nullIfEmpty,
  );
}

Rows _picked(Rows rows, List<int> places) => [
  for (final row in rows)
    [
      for (final at in places)
        if (at < row.length) row[at],
    ],
];

/// Where the [wanted] names are in [columns]; a name that is not there is left
/// out.
List<int> _places(List<String> columns, List<String> wanted) {
  final known = [for (final name in columns) name.toLowerCase()];
  return [
    for (final name in wanted)
      if (known.contains(name.toLowerCase())) known.indexOf(name.toLowerCase()),
  ];
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
