import 'dart:io';

import 'package:coverage_gaps/src/gap.dart';
import 'package:coverage_gaps/src/render.dart';
import 'package:coverage_gaps/src/report.dart';
import 'package:python_compat/arguments.dart';

const String _usage = '''
usage: coverage-gaps [-h] [--json] [--max-files N] [--min-missed N]
                     [--path-prefix PREFIX]
                     report
''';

const String _help =
    '''
$_usage
List uncovered lines/branches from lcov, Cobertura, JaCoCo or coverage.py JSON
reports. Exit 0 covered, 1 gaps, 2 unreadable.

positional arguments:
  report                coverage report file

options:
  -h, --help            show this help message and exit
  --json                emit JSON, not markdown
  --max-files N         list only the N worst files (0 = all)
  --min-missed N        skip files with fewer than N missed lines+branches
  --path-prefix PREFIX  only files whose path starts with PREFIX
''';

const Arguments _arguments = Arguments(
  options: {
    '--json': Option.flag(),
    '--max-files': Option(kind: Kind.integer),
    '--min-missed': Option(kind: Kind.integer),
    '--path-prefix': Option(),
  },
  places: [(name: 'report', kind: Kind.text, optional: false)],
);

/// Runs the command line; gives the exit code: 0 if all is covered, 1 if there
/// are gaps, 2 for wrong words or a report that cannot be read.
int runCoverageGaps(
  List<String> arguments, {
  StringSink? out,
  StringSink? err,
}) {
  final (said, warned) = (out ?? stdout, err ?? stderr);
  try {
    final (:values, :unknown, rest: _) = _arguments.read(arguments);
    if (unknown.isNotEmpty) {
      throw UsageError('unrecognized arguments: ${unknown.join(' ')}');
    }
    final report = loadReport(values['report']! as String);
    final files = selectGaps(
      report.gaps,
      prefix: values['--path-prefix'] as String? ?? '',
      minMissed: values['--min-missed'] as int? ?? 1,
    );
    final most = values['--max-files'] as int? ?? 0;
    final shown = most > 0 ? most : files.length;
    said.write(
      values.containsKey('--json')
          ? '${toJson(report.format, files, shown)}\n'
          : toMarkdown(report.format, files, shown),
    );
    return files.isEmpty ? 0 : 1;
  } on HelpAsked {
    said.write(_help);
    return 0;
  } on UsageError catch (error) {
    warned.write('${_usage}coverage-gaps: error: ${error.message}\n');
    return 2;
  } on ReportError catch (error) {
    warned.writeln('coverage-gaps: ${error.message}');
    return 2;
  }
}
