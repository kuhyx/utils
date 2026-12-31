import 'dart:convert';
import 'dart:io';

/// The output of git; null when it fails.
Future<String?> git(List<String> args) async {
  try {
    final run = await Process.run(
      'git',
      args,
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
    );
    return run.exitCode == 0 ? run.stdout as String : null;
  } on ProcessException {
    return null;
  }
}

/// The ones of [paths] that this branch changed, not committed ones included.
///
/// `pre-commit run --all-files` hands over every manifest, and a branch must
/// not fail for a project it never touched. All of them come back when there
/// is no base to compare with, or when this is not the root of the repo.
Future<List<String>> onlyChanged(List<String> paths) async {
  final base = await _mergeBase();
  final prefix = await git(['rev-parse', '--show-prefix']);
  if (base == null || prefix == null || prefix.trim().isNotEmpty) return paths;
  final edited = await git(['diff', '--name-only', '-z', base]);
  final added = await git([
    'ls-files',
    '--others',
    '--exclude-standard',
    '--full-name',
    '-z',
  ]);
  if (edited == null || added == null) return paths;
  final changed = {...edited.split('\x00'), ...added.split('\x00')};
  return paths.where(changed.contains).toList();
}

Future<String?> _mergeBase() async {
  final own = Platform.environment['DEP_FRESHNESS_BASE'] ?? '';
  final base = own.isEmpty ? 'main' : own;
  for (final ref in [base, 'origin/$base']) {
    final found = await git(['merge-base', 'HEAD', ref]);
    if (found != null && found.trim().isNotEmpty) return found.trim();
  }
  return null;
}
