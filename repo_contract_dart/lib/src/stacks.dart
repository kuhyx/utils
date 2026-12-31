import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';

/// Folders with build output or code of others: never looked into.
const Set<String> pruned = {
  '.git', '.utils', 'node_modules', 'build', '.dart_tool', '.venv', 'venv', //
  'target', '__pycache__', '.gradle', '.idea', 'dist', '.mypy_cache',
  '.ruff_cache', '.pytest_cache', 'Pods', '.godot', 'vendor', 'third_party',
};
const int _maxDepth = 4;
const int _maxFiles = 5000;

// Marker files in the root of a repo.
const Map<String, List<String>> _markers = {
  'flutter': ['pubspec.yaml'],
  'godot': ['project.godot'],
  'gradle': [
    'build.gradle', 'build.gradle.kts', 'settings.gradle', //
    'settings.gradle.kts',
  ],
  'python': ['pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt'],
  'node': ['package.json'],
  'go': ['go.mod'],
  'rust': ['Cargo.toml'],
};
const List<String> _testEnds = [
  '_test.py', '_test.dart', '.test.ts', '.test.js', '.test.tsx', //
  '.spec.ts', '.spec.js', '_test.go', 'Test.kt', 'Test.java', '.bats',
  '_test.gd',
];
const Set<String> _testFolders = {'tests', 'test', 'spec', '__tests__'};

/// Files under [repo], [_maxDepth] deep and about [_maxFiles] at most.
List<PythonPath> _walk(PythonPath repo) {
  final found = <PythonPath>[];
  final base = repo.parts.length;
  for (final step in osWalk(repo)) {
    step.dirs.removeWhere(pruned.contains);
    if (step.root.parts.length - base >= _maxDepth) step.dirs.clear();
    found.addAll(step.files.map((name) => step.root / name));
    if (found.length >= _maxFiles) break;
  }
  return found;
}

/// The stacks of [repo], most specific first; `shell` if it has only scripts.
List<String> detectStacks(PythonPath repo) {
  final stacks = [
    for (final MapEntry(:key, :value) in _markers.entries)
      if (value.any((name) => isFile(repo / name))) key,
  ];
  if (stacks.isEmpty && _walk(repo).any((path) => path.suffix == '.sh')) {
    stacks.add('shell');
  }
  return stacks;
}

/// Whether [repo] has any automated tests.
bool hasTests(PythonPath repo, List<String> stacks) {
  final files = _walk(repo);
  return files.any((path) => _isTest(path, repo)) ||
      _nodeTestScript(repo, stacks);
}

bool _isTest(PythonPath path, PythonPath repo) {
  final folders = path.relativeTo(repo)!.parent.parts;
  final name = path.name;
  return folders.any(_testFolders.contains) ||
      name.startsWith('test_') ||
      _testEnds.any(name.endsWith);
}

/// A real `scripts.test` in package.json, not the placeholder of npm.
bool _nodeTestScript(PythonPath repo, List<String> stacks) {
  if (!stacks.contains('node')) return false;
  final text = readText(repo / 'package.json');
  return text.contains('"test"') && !text.contains('no test specified');
}
