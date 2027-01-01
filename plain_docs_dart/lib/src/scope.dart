import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/src/glossary.dart';
import 'package:python_compat/python_compat.dart';

const Set<String> _docs = {'.md', '.markdown', '.mdx', '.rst'};

// What an agent reads, not a human: the rules would only cost tokens there.
final RegExp _agentName = pythonRegExp(
  r'^(CLAUDE.*|AGENTS|GEMINI|SKILL|copilot-instructions|DOCS-task)\.md$'
  r'|\.(instructions|prompt|agent)\.md$',
);
final RegExp _licence = RegExp('^(?:LICEN[CS]E|COPYING)', caseSensitive: false);

/// Folders with text for agents, code of others, or what a build made.
const Set<String> _skipped = {
  '.claude', 'skills', 'prompts', 'third_party', 'vendor', 'node_modules', //
  '.venv', 'venv', '.git', 'build', 'dist', '.dart_tool', '.pytest_cache',
  'site-packages', '__pycache__',
};
const Set<String> _agentFolders = {'prompts', 'instructions', 'agents'};
final RegExp _hunk = pythonRegExp(
  r'^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@',
  multiLine: true,
);

/// [path] in full and without links; it must exist.
PythonPath realPathOf(PythonPath path) =>
    PythonPath(File(path.text).resolveSymbolicLinksSync());

/// Whether a human reads the file [path].
bool isHumanDoc(PythonPath path) {
  if (!_docs.contains(path.suffix.toLowerCase()) ||
      _agentName.hasMatch(path.name) ||
      _licence.hasMatch(path.name)) {
    return false;
  }
  final folders = path.parent.parts;
  if (folders.any(_skipped.contains)) return false;
  for (var i = 1; i < folders.length; i++) {
    if (folders[i - 1] == '.github' && _agentFolders.contains(folders[i])) {
      return false;
    }
  }
  final real = realPathOf(path);
  final config = RepoConfig.of(real);
  final inside = config.root == null ? null : real.relativeTo(config.root!);
  return inside == null ||
      !config.exclude.any((glob) => fnmatch(inside.text, glob));
}

/// The docs for humans in [folder], in the order of Python.
List<PythonPath> docsIn(PythonPath folder) {
  final found = <PythonPath>[];
  void walk(PythonPath folder) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(folder.text).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entry in entries) {
      final path = folder / entry.path.split('/').last;
      if (entry is Directory) {
        if (!_skipped.contains(path.name)) walk(path);
      } else if (FileSystemEntity.isFileSync(path.text) && isHumanDoc(path)) {
        found.add(path);
      }
    }
  }

  walk(folder);
  return found..sort((a, b) => a.compareTo(b));
}

/// Git, as a hook must ask it.
class Git {
  /// With the variables of the process.
  Git(this._given);

  final Map<String, String> _given;

  // A hook runs at the root of the repo with GIT_DIR set, and maybe
  // GIT_WORK_TREE=. ; `git -C` would read both from the folder of the doc.
  late final Map<String, String> _environment = _pinned();

  Map<String, String> _pinned() {
    final all = {..._given};
    for (final name in ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE']) {
      final path = all[name] ?? '';
      if (path.isNotEmpty) all[name] = File(path).absolute.path;
    }
    if ((all['GIT_DIR'] ?? '').isNotEmpty &&
        (all['GIT_WORK_TREE'] ?? '').isEmpty) {
      final top = _run(['rev-parse', '--show-toplevel'], all).out.trim();
      if (top.isNotEmpty) all['GIT_WORK_TREE'] = top;
    }
    return all;
  }

  static ({int code, String out}) _run(
    List<String> args,
    Map<String, String> environment,
  ) {
    final done = Process.runSync(
      'git',
      args,
      environment: environment,
      includeParentEnvironment: false,
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: null,
    );
    return (code: done.exitCode, out: done.stdout as String);
  }

  ({int code, String out}) _ask(PythonPath path, List<String> args) =>
      _run(['-C', path.parent.text, ...args], _environment);

  /// Whether the file [path] is in a work tree.
  bool holds(PythonPath path) =>
      _ask(path, ['rev-parse', '--is-inside-work-tree']).out.trim() == 'true';

  /// The lines of [path] that are new since HEAD, in the index if [staged];
  /// null when all count: a new file, a repo with no commit, or no repo.
  Set<int>? addedLines(PythonPath path, {required bool staged}) {
    if (!holds(path) ||
        _ask(path, ['ls-files', '--error-unmatch', '--', path.name]).code !=
            0 ||
        _ask(path, ['rev-parse', '--verify', '-q', 'HEAD']).code != 0) {
      return null;
    }
    final diff = _ask(path, [
      'diff', '-U0', '--no-color', '--no-ext-diff', //
      if (staged) '--cached' else 'HEAD',
      '--', path.name,
    ]).out;
    return {
      for (final hunk in _hunk.allMatches(diff))
        for (var i = 0; i < int.parse(hunk[2] ?? '1'); i++)
          int.parse(hunk[1]!) + i,
    };
  }
}
