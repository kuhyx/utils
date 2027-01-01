import 'dart:io';

import 'package:python_config/python_config.dart';
import 'package:utils_scripts/src/shell.dart';

const String _name = 'run_subproject_tests.sh';
const String _python = '/usr/bin/python3';

/// The same pins as the packages that name pytest themselves.
const List<String> _pytest = [
  '--with', 'pytest==9.2.0', '--with', 'pytest-cov==7.1.0', //
];

/// Runs the tests of one Python package from its own folder.
///
/// Its pytest config is relative to that folder, and pre-commit runs from the
/// root of the repo. The tests get an environment that uv makes from its
/// `pyproject.toml`, never the packages that this PC happens to have. Only the
/// interpreter is that of the system, as the one of uv has no matching Tk.
Future<int> runSubprojectTests(List<String> args) async {
  final root = utilsHome;
  if (args.isEmpty) {
    stdout
      ..writeln('Usage: $_name <subproject> [pytest args...]')
      ..writeln(
        '  <subproject>  directory under $root holding a pyproject.toml',
      );
    return 1;
  }
  final name = args.first;
  final folder = '$root/$name';
  final config = File('$folder/pyproject.toml');
  if (!config.existsSync()) {
    fail(
      'Error: no $name/pyproject.toml under $root\n'
      '       (was the subproject renamed or removed?)',
    );
  }
  final extras = _extrasOf(config);
  return await run([
    'uv', 'run', '--quiet', '--no-project', '--isolated', //
    '--python', _python,
    '--with-editable', if (extras.isEmpty) '.' else '.[${extras.join(',')}]',
    ..._pytest,
    'python', '-m', 'pytest', ...args.skip(1),
  ], folder: folder);
}

List<String> _extrasOf(File config) {
  try {
    final project = pythonTomlDecode(config.readAsStringSync())['project'];
    if (project is! Map) fail('Error: ${config.path} has no [project]');
    final extras = project['optional-dependencies'];
    return [if (extras is Map) ...extras.keys.cast<String>()];
  } on FormatException catch (error) {
    fail('Error: ${config.path}: ${error.message}');
  }
}
