import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// `path.resolve()`: links followed, also when the end does not exist.
String resolved(String path) {
  final full = PythonPath(path.startsWith('/') ? path : _here(path));
  var at = '/';
  for (final part in full.parts.skip(1)) {
    if (part == '..') {
      at = PythonPath(at).parent.text;
      continue;
    }
    at = (PythonPath(at) / part).text;
    if (FileSystemEntity.isLinkSync(at)) {
      try {
        at = Directory(at).resolveSymbolicLinksSync();
      } on FileSystemException {
        // It leads nowhere: go to where it points.
        final goal = Link(at).targetSync();
        final up = PythonPath(at).parent;
        if ((up / goal).text != at) at = resolved((up / goal).text);
      }
    }
  }
  return at;
}

String _here(String path) => '${Directory.current.path}/$path';

/// Whether this is a CI run for [repo] itself and GitHub calls it public.
///
/// On a PC nothing in the checkout says so, and the gate does not guess: it
/// checks a table that is there and leaves a missing one to the sweep.
bool ciSaysPublic(PythonPath repo, {Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final event = env['GITHUB_EVENT_PATH'] ?? '';
  final workspace = env['GITHUB_WORKSPACE'] ?? '';
  if (event.isEmpty || workspace.isEmpty) return false;
  if (resolved(workspace) != resolved(repo.text)) return false;
  final text = pythonReadText(event);
  if (text == null) return false;
  try {
    return switch (pythonJsonDecode(text)) {
      {'repository': {'private': false}} => true,
      _ => false,
    };
  } on FormatException {
    return false;
  }
}

/// The name of [repo] in the URL of its origin; empty without an origin.
String originName(PythonPath repo) {
  final git = Process.runSync('git', [
    '-C',
    repo.text,
    'remote',
    'get-url',
    'origin',
  ], stdoutEncoding: utf8);
  var url = pythonStrip(git.stdout as String);
  url = url.replaceFirst(RegExp(r'/+$'), '');
  if (url.endsWith('.git')) url = url.substring(0, url.length - 4);
  return url.replaceAll(':', '/').split('/').last;
}

/// Names of kuhy's public repos that are not archived; none when `gh` cannot
/// answer within a minute.
Set<String> publicNames() {
  try {
    final gh = Process.runSync('timeout', [
      '60', 'gh', 'repo', 'list', '--visibility', 'public', '--no-archived', //
      '--limit', '500', '--json', 'name',
    ], stdoutEncoding: utf8);
    if (gh.exitCode != 0) return const {};
    return {
      for (final row in pythonJsonDecode(gh.stdout as String)! as List)
        (row as Map)['name'] as String,
    };
  } on Object {
    return const {};
  }
}
