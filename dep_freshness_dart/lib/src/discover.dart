import 'dart:convert';
import 'dart:io';

import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/parse_config.dart';
import 'package:dep_freshness/src/parse_small.dart';
import 'package:python_compat/python_compat.dart';

typedef _Parser = List<Dep> Function(PythonPath path);

final Map<String, _Parser> _byName = {
  'pubspec.yaml': parsePubspec,
  'pyproject.toml': parsePyproject,
  'package.json': parsePackageJson,
  'Cargo.toml': parseCargo,
  'go.mod': parseGoMod,
  '.fvmrc': parseFvm,
  '.nvmrc': (path) => parseVersionFile(path, 'node'),
  '.python-version': (path) => parseVersionFile(path, 'python'),
  'gradle-wrapper.properties': parseWrapper,
};
final RegExp _requirements = RegExp(r'^requirements.*\.txt$');

/// What reads [path]; null when it is no manifest.
_Parser? _parserOf(PythonPath path) {
  final name = path.name;
  if (_byName[name] case final parser?) return parser;
  if (_requirements.hasMatch(name)) return parseRequirements;
  if (isWorkflow(path)) return parseWorkflow;
  if (name.endsWith('.versions.toml')) return parseCatalog;
  return isPacmanLock(path) ? parsePacmanLock : null;
}

/// Whether [path] declares dependencies.
bool isManifest(PythonPath path) => _parserOf(path) != null;

/// Every dependency that [path] declares.
List<Dep> parseManifest(PythonPath path) => _parserOf(path)?.call(path) ?? [];

// Build output and vendored code. `.utils` is where CI puts this repo inside
// the one it checks.
const Set<String> _excluded = {
  '.git', 'node_modules', 'build', 'dist', '.dart_tool', '.venv', 'venv', //
  '__pycache__', 'target', 'vendor', '.gradle', 'ios', 'macos', 'windows',
  '.mypy_cache', '.pytest_cache', '.ruff_cache', 'coverage', 'htmlcov',
  '.idea', '.vscode', 'Pods', '.fvm', '.utils',
};

void _walk(PythonPath folder, List<PythonPath> found) {
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(folder.text).listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entry in entries) {
    final path = folder / entry.path.substring(entry.path.lastIndexOf('/') + 1);
    if (entry is Directory) {
      if (!_excluded.contains(path.name)) _walk(path, found);
    } else if (entry is File && isManifest(path)) {
      found.add(path);
    }
  }
}

/// The ones of [paths] that git ignores; none outside a repo.
Future<Set<String>> _ignored(List<PythonPath> paths, PythonPath root) async {
  if (paths.isEmpty) return const {};
  try {
    final git = await Process.start('git', [
      '-C',
      root.text,
      'check-ignore',
      '-z',
      '--stdin',
    ]);
    final out = git.stdout.transform(utf8.decoder).join();
    final quiet = git.stderr.drain<void>();
    git.stdin.write(paths.map((path) => path.text).join('\x00'));
    // Git ends before it has read all when this is no repo.
    await git.stdin.close().catchError((_) {});
    final names = await out;
    await quiet;
    return switch (await git.exitCode) {
      0 || 1 => names.split('\x00').toSet(),
      _ => const {},
    };
  } on ProcessException {
    return const {};
  }
}

/// Every manifest under [root] that a commit can hold, sorted.
Future<List<PythonPath>> findManifests(PythonPath root) async {
  final found = <PythonPath>[];
  _walk(root, found);
  final ignored = await _ignored(found, root);
  return found.where((path) => !ignored.contains(path.text)).toList()
    ..sort((a, b) => a.compareTo(b));
}
