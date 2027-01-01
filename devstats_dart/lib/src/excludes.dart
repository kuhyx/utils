import 'package:python_compat/python_compat.dart';

/// What a changed line counts as.
enum Bucket {
  /// Source: the headline.
  code,

  /// Docs and translations: a row of their own.
  docs,

  /// Made by a tool, data, or code of others.
  excluded,
}

/// The exclude list: the first match wins.
///
/// A rule with a slash at the end matches any folder of a path, another one is
/// a glob for the name of the file. The order has reasons; they are in
/// `../devstats/excludes.py`.
const List<(Bucket, String)> rules = [
  (Bucket.code, 'godot_dev_tools/'),
  (Bucket.excluded, 'node_modules/'),
  (Bucket.excluded, 'vendor/'),
  (Bucket.excluded, 'third_party/'),
  (Bucket.excluded, 'addons/'),
  (Bucket.excluded, '.venv/'),
  (Bucket.excluded, '.dart_tool/'),
  (Bucket.excluded, 'dist/'),
  (Bucket.excluded, 'build/'),
  (Bucket.excluded, 'generated/'),
  (Bucket.excluded, 'htmlcov/'),
  (Bucket.excluded, 'coverage/'),
  (Bucket.excluded, '__snapshots__/'),
  (Bucket.code, 'package.json'),
  (Bucket.code, 'tsconfig*.json'),
  (Bucket.code, 'jsconfig.json'),
  (Bucket.code, 'deno.json'),
  (Bucket.code, 'requirements*.txt'),
  (Bucket.code, 'CMakeLists.txt'),
  (Bucket.docs, 'docs/'),
  (Bucket.docs, 'doc/'),
  (Bucket.docs, 'l10n/'),
  (Bucket.docs, 'locales/'),
  (Bucket.docs, 'i18n/'),
  (Bucket.docs, 'translations/'),
  (Bucket.excluded, '*.lock'),
  (Bucket.excluded, '*.lockb'),
  (Bucket.excluded, 'package-lock.json'),
  (Bucket.excluded, 'npm-shrinkwrap.json'),
  (Bucket.excluded, 'pnpm-lock.yaml'),
  (Bucket.excluded, 'go.sum'),
  (Bucket.excluded, '*.g.dart'),
  (Bucket.excluded, '*.freezed.dart'),
  (Bucket.excluded, '*.mocks.dart'),
  (Bucket.excluded, '*.gr.dart'),
  (Bucket.excluded, '*.pb.go'),
  (Bucket.excluded, '*_pb2.py'),
  (Bucket.excluded, '*.min.js'),
  (Bucket.excluded, '*.min.css'),
  (Bucket.excluded, '*.map'),
  (Bucket.excluded, 'coverage.xml'),
  (Bucket.excluded, 'lcov.info'),
  (Bucket.excluded, '*.lcov'),
  (Bucket.excluded, '*.import'),
  (Bucket.excluded, '*.uid'),
  (Bucket.excluded, '*.snap'),
  (Bucket.code, '*.py'),
  (Bucket.code, '*.dart'),
  (Bucket.code, '*.ts'),
  (Bucket.code, '*.tsx'),
  (Bucket.code, '*.js'),
  (Bucket.code, '*.jsx'),
  (Bucket.code, '*.mjs'),
  (Bucket.code, '*.gd'),
  (Bucket.code, '*.go'),
  (Bucket.code, '*.kt'),
  (Bucket.code, '*.kts'),
  (Bucket.code, '*.java'),
  (Bucket.code, '*.sh'),
  (Bucket.code, '*.c'),
  (Bucket.code, '*.h'),
  (Bucket.code, '*.cpp'),
  (Bucket.code, '*.rs'),
  (Bucket.code, '*.lua'),
  (Bucket.excluded, 'data/'),
  (Bucket.excluded, 'assets/'),
  (Bucket.excluded, 'fixtures/'),
  (Bucket.excluded, '*.json'),
  (Bucket.excluded, '*.jsonl'),
  (Bucket.excluded, '*.ndjson'),
  (Bucket.excluded, '*.geojson'),
  (Bucket.excluded, '*.csv'),
  (Bucket.excluded, '*.tsv'),
  (Bucket.excluded, '*.txt'),
  (Bucket.excluded, '*.tcx'),
  (Bucket.excluded, '*.gpx'),
  (Bucket.excluded, '*.tres'),
  (Bucket.excluded, '*.svg'),
  (Bucket.excluded, '*.log'),
  (Bucket.docs, '*.md'),
  (Bucket.docs, '*.mdx'),
  (Bucket.docs, '*.rst'),
  (Bucket.docs, '*.adoc'),
  (Bucket.docs, '*.arb'),
  (Bucket.docs, '*.po'),
  (Bucket.docs, '*.pot'),
  (Bucket.docs, 'LICENSE*'),
  (Bucket.docs, 'COPYING*'),
];

final List<(Bucket, bool Function(List<String>, String))> _tests = [
  for (final (bucket, rule) in rules) (bucket, _testOf(rule)),
];

bool Function(List<String>, String) _testOf(String rule) {
  if (rule.endsWith('/')) {
    final folder = rule.substring(0, rule.length - 1);
    return (folders, _) => folders.contains(folder);
  }
  final pattern = globPattern(rule);
  return (_, name) => pattern.hasMatch(name);
}

final Map<String, Bucket> _known = {};

/// What the lines of the file [path] count as.
Bucket classify(String path) => _known[path] ??= _classify(path);

Bucket _classify(String path) {
  final parts = path.split('/');
  final name = parts.removeLast();
  for (final (bucket, matches) in _tests) {
    if (matches(parts, name)) return bucket;
  }
  return Bucket.code;
}
