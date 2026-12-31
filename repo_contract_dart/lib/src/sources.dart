import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';

final Map<String, RegExp> _patterns = {
  'test': RegExp(
    'pytest|flutter test|vitest|jest|go test|cargo (nextest|test)'
    '|gradlew.* test|bats',
  ),
  'lint': RegExp(
    'ruff|flutter analyze|dart analyze|eslint|golangci|clippy|shellcheck'
    '|pre-commit run|ktlint',
  ),
  'coverage': RegExp('--cov|--coverage|llvm-cov|jacoco|coverage run'),
};

/// Targets of a Makefile that fit an entry.
const Map<String, List<String>> makeTargets = {
  'run': ['run', 'start', 'dev'],
  'test': ['test', 'tests', 'check'],
  'lint': ['lint'],
  'coverage': ['coverage', 'cov'],
};

/// Scripts of package.json that fit an entry.
const Map<String, List<String>> npmScripts = {
  'run': ['start', 'dev'],
  'test': ['test'],
  'lint': ['lint'],
  'coverage': ['coverage', 'test:coverage', 'test:cov'],
};

const String _s = '[$pythonSpaceClass]';
final RegExp _span = RegExp(r'`([^`\n]+)`');
final RegExp _make = RegExp(r'(?<![^\n])([A-Za-z0-9_.-]+):(?!=)');
final RegExp _ciRun = RegExp(
  '^$_s*(?:-$_s*)?run:$_s*([^$pythonSpaceClass].*?)$_s*\$',
  dotAll: true,
);

/// The spans in backticks of a CLAUDE.md that look like commands.
List<String> docCommands(String text) => [
  for (final match in _span.allMatches(text))
    if (match[1]! case final span
        when span.contains(' ') && !'/~'.contains(span[0]))
      span,
];

/// The targets that the Makefile of [repo] has.
Set<String> targetsOf(PythonPath repo) => {
  for (final match in _make.allMatches(readText(repo / 'Makefile'))) match[1]!,
};

/// `scripts` of package.json; empty if there is none.
Map<String, Object?> packageScripts(PythonPath repo) {
  try {
    final data = pythonJsonDecode(readText(repo / 'package.json'));
    if (data case {'scripts': final Map<String, Object?> scripts}) {
      return scripts;
    }
  } on FormatException {
    // No package.json, or a broken one.
  }
  return const {};
}

/// The `run:` commands on one line in the workflows, without expressions.
List<String> ciCommands(PythonPath repo) => [
  for (final file in workflowFiles(repo))
    for (final line in pythonSplitLines(readText(file)))
      if (_ciRun.firstMatch(line)?[1] case final command?
          when !command.contains(r'${{') &&
              !const {'|', '>', '|-'}.contains(command))
        command,
];

/// The first of [commands] that does what the entry [key] says.
String? firstMatch(String key, List<String> commands) {
  final pattern = _patterns[key];
  if (pattern == null) return null;
  for (final command in commands) {
    final covers = _patterns['coverage']!.hasMatch(command);
    if (pattern.hasMatch(command) && covers == (key == 'coverage')) {
      return command;
    }
  }
  return null;
}
