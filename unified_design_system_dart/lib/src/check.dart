import 'dart:async';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// The outcome of one check.
typedef Check = ({bool ok, String why});

/// A source does not look as the check needs it: it must not pass by that.
class SourceMoved implements Exception {
  /// With what is not there.
  const SourceMoved(this.message);

  /// What is not there.
  final String message;
}

/// The repo with all token sources: the parent of the folder that
/// `UNIFIED_DESIGN_SYSTEM` names.
String rootOf(Map<String, String> environment) =>
    PythonPath(designFolderOf(environment)).parent.text;

/// The folder `unified-design-system`; without the variable the one right here.
String designFolderOf(Map<String, String> environment) =>
    environment['UNIFIED_DESIGN_SYSTEM'] ?? 'unified-design-system';

/// Runs [work]; a source that is not there or has moved is one line and 1.
Future<int> guarded(
  String program,
  StringSink err,
  FutureOr<int> Function() work,
) async {
  try {
    return await work();
  } on SourceMoved catch (error) {
    err.writeln(error.message);
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    err.writeln('$program: ${error.path}: $why');
  }
  return 1;
}

/// The text of a source, which must be there.
String readSource(String path) =>
    pythonReadText(path) ?? (throw SourceMoved('cannot read $path'));

/// One line for each of [checks].
void tell(Iterable<Check> checks, StringSink out) {
  for (final check in checks) {
    out.writeln('${check.ok ? 'PASS' : 'FAIL'} ${check.why}');
  }
}

/// The line at the end, and the exit code.
int summary(Iterable<Check> checks, StringSink out) {
  final failures = checks.where((check) => !check.ok).length;
  out.writeln('\n$failures failing check(s)');
  return failures == 0 ? 0 : 1;
}

/// [names] in the order of Python.
List<String> sorted(Iterable<String> names) =>
    names.toList()..sort(compareByCodePoint);
