import 'dart:convert';
import 'dart:io';

import 'package:gate_stamp/src/shell.dart';
import 'package:python_compat/lock.dart';

/// Waits for the lock of the record [path].
Future<FileLock> lockRecord(String path) async {
  try {
    return await FileLock.of('$path.lock');
  } on FileSystemException {
    stderr.writeln('$scriptName: cannot open $path.lock');
    throw const Stop(1);
  }
}

/// The records lie in the folder that all worktrees of a repo share: a tree
/// gated in one of them may be pushed from another.
String recordPath(String name) =>
    '${mustGit(['rev-parse', '--git-common-dir'])}/$name';

/// The lines of a record; none if it is not there.
List<String> recordLines(String path) {
  final file = File(path);
  if (!file.existsSync()) return [];
  final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// Puts [lines] in place of the record in one step.
void replaceRecord(String path, List<String> lines) {
  File('$path.tmp')
    ..writeAsStringSync(lines.map((line) => '$line\n').join())
    ..renameSync(path);
}
