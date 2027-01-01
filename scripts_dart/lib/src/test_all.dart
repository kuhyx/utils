import 'dart:io';

import 'package:utils_scripts/src/shell.dart';

/// Not packages: the pages of the credit bar in a real browser, and the files
/// that are made from one source.
final Map<String, Future<bool> Function()> _extras = {
  'credit_pages': _creditPages,
  'generated': _generated,
};

final RegExp _manifest = RegExp(
  r'^(.+)/(pyproject\.toml|pubspec\.yaml|package\.json|test\.sh)$',
);
final RegExp _ownTests = RegExp(r'^([^/]+)/tests/test_[^/]+\.py$');

/// Tests every package of this repo, one after the other, also after a red
/// one; the red ones are named at the end. `--list` only names the packages.
Future<int> runTestAll(List<String> args) async {
  Directory.current = utilsHome;
  if (args.firstOrNull == '--list') {
    _packages().forEach(stdout.writeln);
    return 0;
  }
  final packages = args.isEmpty ? _packages() : args;
  final red = <String>[];
  for (final package in packages) {
    stdout.writeln('== $package');
    final green = await (_extras[package] ?? () => _package(package))();
    if (!green) red.add(package);
  }
  if (red.isEmpty) {
    stdout.writeln('all ${packages.length} packages passed');
    return 0;
  }
  for (final package in red) {
    stdout.writeln('FAILED $package');
  }
  return 1;
}

/// A package is a folder with a tracked manifest or `test.sh`, or a top-level
/// folder with Python tests of its own.
List<String> _packages() => [
  ...sortedOnce([
    for (final file in linesOf(must('git', ['ls-files'])))
      if (!file.contains('/example/'))
        ?(_manifest.firstMatch(file) ?? _ownTests.firstMatch(file))?.group(1),
  ]),
  ..._extras.keys,
];

/// Runs every kind of test that [folder] has, also after a red one.
Future<bool> _package(String folder) async {
  if (folder.isEmpty || !Directory(folder).existsSync()) {
    stdout.writeln("no package named '$folder'");
    return false;
  }
  bool has(String file) => File('$folder/$file').existsSync();
  final ends = [
    if (has('pyproject.toml'))
      await passes(
        [
          ..._ownScreen(),
          'scripts/run_subproject_tests.sh', folder, '-q', '--tb=short', //
        ],
        // A package next to the others, and some of them import it.
        environment: {'PYTHONPATH': '${Directory.current.path}/kuhy_credit'},
      )
    else if (_hasPythonTests(folder))
      await passes(
        ['python3', '-m', 'pytest', '-q', '--tb=short', '$folder/tests'],
        environment: {'PYTHONPATH': '.'},
      ),
    if (has('pubspec.yaml')) await _dart(folder),
    if (has('package.json'))
      await allOf([
        () => passes([
          'pnpm', 'install', '--frozen-lockfile', '--silent', //
        ], folder: folder),
        () => passes(['pnpm', 'test'], folder: folder),
      ]),
    if (has('test.sh')) await passes(['$folder/test.sh']),
  ];
  return ends.every((green) => green);
}

/// Python tests that open a window get a screen of their own, never kuhy's.
List<String> _ownScreen() => ask('which', ['xvfb-run']).code == 0
    ? ['xvfb-run', '-a', '-s', '-screen 0 1600x1200x24']
    : [];

bool _hasPythonTests(String folder) {
  final tests = Directory('$folder/tests');
  return tests.existsSync() &&
      tests.listSync().any(
        (file) => RegExp(r'/test_[^/]*\.py$').hasMatch(file.path),
      );
}

Future<bool> _dart(String folder) async {
  // A test of plain Dart may start the dart that runs it, and that of
  // `flutter test` is another program.
  final manifest = File('$folder/pubspec.yaml').readAsStringSync();
  final tool = manifest.contains('sdk: flutter') ? 'flutter' : 'dart';
  final test = [tool, 'test', '--reporter=failures-only'];
  final green = await allOf([
    () => passes([tool, 'pub', 'get'], folder: folder, words: Words.errorsOnly),
    () => passes(test, folder: folder),
  ]);
  final forBrowser = _browserTests(folder);
  if (forBrowser.isEmpty) return green;
  // The wrapper in /usr/local/bin hides the line that tells flutter that the
  // browser is ready.
  final web = await passes(
    [...test.take(2), '--platform', 'chrome', test.last, ...forBrowser],
    folder: folder,
    environment: {'CHROME_EXECUTABLE': '/usr/bin/chromium'},
  );
  return green && web;
}

/// Tests of what only a browser has.
List<String> _browserTests(String folder) {
  final found = Process.runSync('grep', [
    '-rlF', "@TestOn('browser')", 'test', //
  ], workingDirectory: folder);
  return linesOf(trimEnd(found.stdout as String))..sort();
}

Future<bool> _creditPages() async {
  const example = 'kuhy_credit/flutter/example';
  final web = await passes(['python3', 'kuhy_credit/e2e/web_e2e.py']);
  final flutter = await allOf([
    for (final command in const [
      ['flutter', 'pub', 'get'],
      ['flutter', 'build', 'web', '--release'],
    ])
      () => passes(command, folder: example, words: Words.errorsOnly),
    () => passes(['python3', 'kuhy_credit/e2e/flutter_web_e2e.py']),
  ]);
  return web && flutter;
}

/// Files that are made from one source must still match it.
Future<bool> _generated() async {
  final ends = [
    await passes([
      'python3', '-m', 'generator.generate', '--check', //
    ], folder: 'kuhy_credit'),
    for (final check in ['palette_check', 'ramp_check', 'structural_check'])
      await passes(['python3', 'unified-design-system/scripts/$check.py']),
    await passes(['scripts/check_md_naming.sh', '--all']),
  ];
  return ends.every((green) => green);
}
