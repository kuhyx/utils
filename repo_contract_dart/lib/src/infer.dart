import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/contract.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/launcher.dart';
import 'package:repo_contract/src/sources.dart';
import 'package:repo_contract/src/stacks.dart';

/// How the tests of a Flutter app run.
const String flutterTest = 'flutter test --reporter=compact';

/// The script that runs only the tests of what changed.
const String testChanged = 'scripts/test_changed.sh';
const String _noTests = 'n/a: no automated tests yet';
const String _dropped = 'n/a: dropped (kuhy, 2026-11-27)';
const String _noCoverage = 'n/a: no coverage tooling for this stack';

/// The report that each stack's coverage command writes.
const Map<String, String> _reports = {
  'python': 'coverage.xml',
  'flutter': 'coverage/lcov.info',
  'node': 'coverage/lcov.info',
  'go': 'coverage.out',
  'rust': 'lcov.info',
  'gradle': 'build/reports/jacoco/test/jacocoTestReport.xml',
};
const String _s = '[$pythonSpaceClass]';
final RegExp _verboseToken = RegExp('$_s(-v+|--verbose)(?=$_s|\$)');
final RegExp _quietFlag = RegExp('$_s-q+(?![$pythonWordClass])', unicode: true);

/// A `## Commands` section for a repo that has none.
class Proposal {
  /// A proposal for a repo of [stack].
  Proposal(this.stack);

  /// The main stack; `unknown` without one.
  final String stack;

  /// The text of each entry, ready to write.
  final Map<String, String> values = {};

  /// Where each came from, for the reader.
  final List<String> notes = [];

  /// The `- key: value` lines, in the order of the contract.
  List<String> get lines => [
    for (final key in keys)
      if (values[key] case final value?) '- $key: $value',
  ];

  /// [command] as the text of the entry [key]; notes its [source].
  String _format(String? command, String key, String source) {
    if (command == null || command.isEmpty) {
      notes.add('$key: could not infer, fill in');
      return '`<FILL IN>`';
    }
    if (command.startsWith('n/a')) {
      notes.add('$key: $command');
      return command;
    }
    notes.add('$key: from $source');
    return '`${quiet(command)}`';
  }
}

/// [command] without verbose flags, and with the quiet flag of its tool.
String quiet(String command) {
  var out = command.replaceAll(_verboseToken, '');
  if (out.contains('pytest') && !_quietFlag.hasMatch(out)) {
    out = out.replaceFirst('pytest', 'pytest -q');
  }
  if (out.contains('flutter test') &&
      !out.contains('--reporter') &&
      !out.contains(' -r ')) {
    out += ' --reporter=compact';
  }
  return isVerbose(out) ? out.replaceAll('--reporter=expanded', '') : out;
}

/// The package manager of a node repo, from its lock file.
String packageManager(PythonPath repo) {
  if (isFile(repo / 'pnpm-lock.yaml')) return 'pnpm';
  return isFile(repo / 'yarn.lock') ? 'yarn' : 'npm';
}

String _pythonPrefix(PythonPath repo) {
  if (isFile(repo / 'uv.lock')) return 'uv run';
  return isFile(repo / 'poetry.lock') ? 'poetry run' : 'python3 -m';
}

/// The test runner of Godot is an addon: GUT or gdUnit4.
String? _godotTest(PythonPath repo) {
  if (isFile(repo / 'addons/gut/gut_cmdln.gd')) {
    return 'godot --headless -s addons/gut/gut_cmdln.gd -gexit -glog=0';
  }
  if (!isFolder(repo / 'addons/gdUnit4')) return null;
  return 'godot --headless -s -d addons/gdUnit4/bin/GdUnitCmdTool.gd'
      ' -a res://tests';
}

/// What a repo of [stack] usually runs for the entry [key].
String? _stackDefault(PythonPath repo, String stack, String key) => switch ((
  stack,
  key,
)) {
  ('python', 'test') => '${_pythonPrefix(repo)} pytest -q',
  ('flutter', 'run') => 'flutter run',
  ('flutter', 'test') => flutterTest,
  ('node', 'test') => '${packageManager(repo)} test --silent',
  ('go', 'test') => 'go test ./...',
  ('rust', 'test') => 'cargo test --quiet',
  ('gradle', 'test') => './gradlew test --quiet',
  ('python', 'coverage') =>
    '${_pythonPrefix(repo)} pytest -q --cov --cov-branch --cov-report=xml',
  ('flutter', 'coverage') => '$flutterTest --coverage',
  ('node', 'coverage') => '${packageManager(repo)} test --silent --coverage',
  ('go', 'coverage') => 'go test -coverprofile=coverage.out ./...',
  ('rust', 'coverage') => 'cargo llvm-cov --lcov --output-path lcov.info',
  ('gradle', 'coverage') => './gradlew jacocoTestReport --quiet',
  ('shell' || 'godot', 'coverage') => _noCoverage,
  ('godot', 'run') => 'godot --path .',
  ('godot', 'test') => _godotTest(repo),
  _ => null,
};

/// The Flutter apps below the root of [repo]: `app`, `apps/app`.
///
/// The stack is read at the root only, so without this a Python repo with its
/// app in `app/` would get no `run:`, and its app tests would never run.
List<String> nestedFlutterApps(PythonPath repo) => [
  for (final app in flutterApps(repo, having: platforms))
    if (app.relativeTo(repo)!.text case final rel when rel != '.') rel,
];

String _stackRun(PythonPath repo, String stack) {
  String when({required bool found, required String run, required String no}) =>
      found ? run : 'n/a: library ($no)';
  switch (stack) {
    case 'python':
      for (final name in ['main.py', '__main__.py', 'app.py']) {
        if (isFile(repo / name)) return 'python3 $name';
      }
      return 'n/a: library (no entry point found)';
    case 'go':
      final found = isFile(repo / 'main.go');
      return when(found: found, run: 'go run .', no: 'no main.go');
    case 'rust':
      final found = isFile(repo / 'src/main.rs');
      return when(found: found, run: 'cargo run', no: 'no src/main.rs');
    case 'gradle':
      final found = isFolder(repo / 'app');
      const run = './gradlew installDebug';
      return when(found: found, run: run, no: 'no app module');
    case 'node':
      return 'n/a: library (no start/dev script)';
  }
  return 'n/a: collection of scripts, no single entry point';
}

String _runDefault(PythonPath repo, String stack) {
  final guess = _stackRun(repo, stack);
  if (!guess.startsWith('n/a')) return guess;
  final apps = nestedFlutterApps(repo);
  return apps.isEmpty ? guess : 'cd ${apps.first} && flutter run';
}

/// The command for [key] and where it is from: CLAUDE.md, then the Makefile,
/// scripts/, package.json, the workflows, and what the stack usually has.
(String?, String) _pick(
  PythonPath repo,
  String key,
  String stack,
  List<String> doc,
  List<String> ci,
) {
  if (firstMatch(key, doc) case final found?) return (found, 'CLAUDE.md');
  final targets = targetsOf(repo);
  for (final name in makeTargets[key] ?? const <String>[]) {
    if (targets.contains(name)) return ('make $name', 'Makefile');
  }
  if (isFile(repo / 'scripts' / '$key.sh')) {
    return ('scripts/$key.sh', 'scripts/');
  }
  if (key == 'run' && isFile(repo / 'run.sh')) return ('./run.sh', 'run.sh');
  final scripts = stack == 'node'
      ? packageScripts(repo)
      : const <String, Object?>{};
  for (final name in npmScripts[key] ?? const <String>[]) {
    if (scripts.containsKey(name)) {
      return ('${packageManager(repo)} run $name', 'package.json');
    }
  }
  if (firstMatch(key, ci) case final found?) return (found, 'CI workflow');
  return (_stackDefault(repo, stack, key), 'stack default');
}

/// The proposal for the first of [stacks].
Proposal propose(PythonPath repo, List<String> stacks) {
  final stack = stacks.firstOrNull ?? 'unknown';
  final proposal = Proposal(stack);
  final values = proposal.values;
  final doc = docCommands(readText(repo / 'CLAUDE.md'));
  final ci = ciCommands(repo);
  final tested = hasTests(repo, stacks);
  final (run, from) = _pick(repo, 'run', stack, doc, ci);
  values['run'] = proposal._format(
    run ?? _runDefault(repo, stack),
    'run',
    from,
  );
  values['lint'] = _dropped;
  if (!tested && const {'godot', 'shell', 'unknown'}.contains(stack)) {
    for (final key in ['test', 'test-changed', 'coverage', 'coverage-gaps']) {
      values[key] = _noTests;
    }
    proposal.notes.add('no tests detected: test chain proposed as n/a');
    return proposal;
  }
  var (test, source) = _pick(repo, 'test', stack, doc, ci);
  if (test == null) {
    if (nestedFlutterApps(repo).firstOrNull case final app?) {
      (test, source) = ('cd $app && $flutterTest', 'Flutter app in $app/');
    }
  }
  values['test'] = proposal._format(test, 'test', source);
  values['test-changed'] = '`$testChanged`';
  final (coverage, origin) = _pick(repo, 'coverage', stack, doc, ci);
  final command = proposal._format(coverage, 'coverage', origin);
  values['coverage'] = command;
  if (command.startsWith('n/a')) {
    values['coverage-gaps'] = _noCoverage;
  } else if (_reports[stack] case final report?) {
    values['coverage-gaps'] = '`$lister $report`';
  } else {
    values['coverage-gaps'] = '`<FILL IN>`';
    proposal.notes.add('coverage-gaps: unknown report path, fill in');
  }
  if (!tested) {
    proposal.notes.add('no tests detected, but the stack normally has them');
  }
  return proposal;
}
