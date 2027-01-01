import 'dart:io';

import 'package:utils_scripts/src/shell.dart';

/// Packages that gate every repo: a change with no tests of its own may have
/// changed what they see.
const List<String> _gates = [
  'agent_ready', 'coverage_gaps', 'dep_freshness', 'file_length', //
  'home_paths', 'md_naming', 'repo_contract',
];

final RegExp _code = RegExp(r'\.(py|sh|yaml|yml|toml|json)$', dotAll: true);

/// Runs only the tests that belong to what differs from HEAD.
///
/// A change belongs to its top-level folder: one with a `pyproject.toml` runs
/// as a package, one with `tests/` runs from the root. Code that belongs to
/// neither runs the gates, when nothing else is to run.
Future<int> runTestChanged(List<String> args) async {
  Directory.current = must('git', ['rev-parse', '--show-toplevel']);
  final changed = sortedOnce([
    ...linesOf(ask('git', ['diff', '--name-only', 'HEAD']).out),
    ...linesOf(must('git', ['ls-files', '--others', '--exclude-standard'])),
  ]).where(_exists).toList();
  if (changed.isEmpty) {
    stdout.writeln('no changes vs HEAD: nothing to test');
    return 0;
  }
  final code = changed.where(_code.hasMatch);
  var folders = sortedOnce([
    for (final file in code)
      if (_hasTests(file)) file.split('/').first,
  ]);
  if (folders.isEmpty) {
    if (code.isEmpty) {
      stdout.writeln('no code changes: nothing to test');
      return 0;
    }
    stdout.writeln('no mapped tests: running shared-gate suites');
    folders = _gates;
  }
  var worst = 0;
  for (final folder in folders) {
    final ended = await _test(folder);
    if (ended != 0) worst = ended;
  }
  return worst;
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

bool _hasTests(String file) {
  final parts = file.split('/');
  return parts.length > 1 &&
      (Directory('${parts.first}/tests').existsSync() ||
          File('${parts.first}/pyproject.toml').existsSync());
}

Future<int> _test(String folder) async {
  if (File('$folder/pyproject.toml').existsSync()) {
    return await run([
      'scripts/run_subproject_tests.sh', folder, '-q', '--tb=short', //
    ]);
  }
  if (!Directory('$folder/tests').existsSync()) return 0;
  return await run(
    ['python3', '-m', 'pytest', '-q', '--tb=short', '$folder/tests'],
    environment: {'PYTHONPATH': '.'},
  );
}
