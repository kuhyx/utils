import 'dart:io';

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/conformance_count.dart';
import 'package:unified_design_system/src/words.dart';

/// An object of JSON.
typedef Json = Map<String, Object?>;

const Words _words = Words(
  'conformance.py',
  '[-h] [--json] [--previous PREVIOUS] repo',
  '''
Design-token conformance per UI surface: tokens used vs raw literals.

positional arguments:
  repo

options:
  -h, --help           show this help message and exit
  --json               print JSON
  --previous PREVIOUS  earlier --json output
''',
  Arguments(
    options: {'--json': Option.flag(), '--previous': Option()},
    places: [(name: 'repo', kind: Kind.text, optional: false)],
  ),
);

/// The count of a whole repo, as `--json` prints it.
Json reportOf(PythonPath repo) {
  final surfaces = scan(repo);
  return {
    'repo': repo.text,
    'surfaces': [for (final surface in surfaces) surface.json],
    'totals': surfaces
        .fold(const Surface('TOTAL'), (sum, one) => sum + one)
        .json,
  };
}

/// An earlier report; throws a [FormatException] if it is none.
Json previousOf(String path) {
  final data = pythonJsonDecodeBytes(File(path).readAsBytesSync());
  if (data case {
    'surfaces': final List<Object?> surfaces,
    'totals': Map<String, Object?>(),
  } when surfaces.every((one) => one is Json && one.containsKey('name'))) {
    return data as Json;
  }
  throw const FormatException('not a conformance report');
}

double _number(Object? value) => switch (value) {
  true => 1,
  final num number => number.toDouble(),
  final BigInt number => number.toDouble(),
  _ => 0,
};

List<Json> _rowsOf(Json report) => [
  ...(report['surfaces']! as List<Object?>).cast<Json>(),
  report['totals']! as Json,
];

/// What changed since [previous], for each surface and for all.
Json changeSince(Json previous, Json report) {
  final before = {
    for (final row in _rowsOf(previous)..removeLast())
      pythonStrOf(row['name']): row,
    'TOTAL': previous['totals']! as Json,
  };
  Json change(Json row) {
    final old = before[row['name']] ?? const {};
    double by(String key) => _number(row[key]) - _number(old[key]);
    final none = row['conformance'] == null || old['conformance'] == null;
    return {
      'name': row['name'],
      'token_usages': by('token_usages'),
      'raw_literals': by('raw_literals'),
      'conformance': none ? null : roundedToTenth(by('conformance')),
    };
  }

  return {
    'rows': [for (final row in _rowsOf(report)) change(row)],
  };
}

String _cell(Object? value, {bool signed = false}) {
  if (value == null) return '-';
  final text = pythonGeneral(_number(value));
  return signed && !text.startsWith('-') ? '+$text' : text;
}

/// The report for a terminal; [change] adds three columns.
String tableOf(Json report, Json? change) {
  final changes = {
    for (final row in change?['rows'] as List<Json>? ?? const <Json>[])
      row['name']: row,
  };
  const counts = ['token_usages', 'raw_literals', 'conformance'];
  final rows = [
    [
      ...['surface', 'files', 'tokens', 'raw', 'conf%'],
      if (change != null) ...['d.tokens', 'd.raw', 'd.conf'],
    ],
    for (final row in _rowsOf(report))
      [
        row['name']! as String,
        for (final key in ['files', ...counts]) _cell(row[key]),
        if (change != null)
          for (final key in counts)
            _cell(changes[row['name']]![key], signed: true),
      ],
  ];
  final widths = [for (final _ in rows.first) 0];
  for (final row in rows) {
    for (final (at, cell) in row.indexed) {
      final width = cell.runes.length;
      if (width > widths[at]) widths[at] = width;
    }
  }
  return [
    for (final row in rows)
      [
        for (final (at, cell) in row.indexed)
          '$cell${' ' * (widths[at] - cell.runes.length)}',
      ].join('  ').replaceFirst(_end, ''),
  ].join('\n');
}

final RegExp _end = RegExp('[$pythonSpaceClass]+\$');

/// Counts tokens and written out values of a repo; gives the exit code: 2 for
/// wrong words or a report that cannot be read.
Future<int> runConformance(
  List<String> arguments, {
  StringSink? out,
  StringSink? err,
}) {
  final (said, warned) = (out ?? stdout, err ?? stderr);
  return _words.read(
    arguments,
    said,
    warned,
    (values) => guarded('conformance', warned, () {
      final repo = PythonPath(values['repo']! as String).text;
      if (!FileSystemEntity.isDirectorySync(repo)) {
        warned.writeln('not a directory: $repo');
        return 2;
      }
      final report = reportOf(
        PythonPath(Directory(repo).resolveSymbolicLinksSync()),
      );
      Json? change;
      if (values['--previous'] case final String previous) {
        final path = PythonPath(previous).text;
        try {
          change = changeSince(previousOf(path), report);
        } on FileSystemException catch (error) {
          final why = error.osError;
          warned.writeln(
            'cannot read previous report: '
            '[Errno ${why?.errorCode}] ${why?.message}: ${pythonReprOf(path)}',
          );
          return 2;
        } on FormatException catch (error) {
          warned.writeln('cannot read previous report: ${error.message}');
          return 2;
        }
      }
      said.writeln(
        values.containsKey('--json')
            ? pythonJsonEncode({...report, 'delta': ?change}, indent: 2)
            : tableOf(report, change),
      );
      return 0;
    }),
  );
}
