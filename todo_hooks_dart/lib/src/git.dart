import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/run.dart';

const Duration _patience = Duration(seconds: 15);
final RegExp _taskId = pythonRegExp(
  '[0-9a-fA-F][0-9a-fA-F-]{7,35}',
  full: true,
);
final RegExp _slashes = RegExp(r'^/+|/+$');
final RegExp _scheme = RegExp('^[a-zA-Z][a-zA-Z0-9+.-]*:');

/// A checkout.
class Repo {
  /// The checkout whose top is [root].
  Repo.at(this._context, this.root);

  final Context _context;

  /// Its top folder.
  final PythonPath root;

  /// The checkout that [folder] is in; null when there is none.
  static Future<Repo?> around(Context context, String folder) async {
    final top = await Repo.at(context, PythonPath(folder)).git([
      'rev-parse', '--show-toplevel', //
    ]);
    if (top == null || top.isEmpty) return null;
    return Repo.at(
      context,
      PythonPath(Directory(top).resolveSymbolicLinksSync()),
    );
  }

  /// What git says; null when it fails.
  Future<String?> git(List<String> words) async {
    try {
      final ended = await runFor(
        _patience,
        'git',
        words,
        folder: root.text,
        environment: _context.environment,
      );
      return ended.code == 0 ? pythonStrip(ended.out) : null;
    } on ProcessException {
      return null;
    }
  }

  /// The address it is pushed to.
  Future<String?> origin() => git(['remote', 'get-url', 'origin']);

  /// The `kuhyx/<name>` that a note for it carries. Without a remote the name
  /// is that of the folder.
  Future<String> noteName() async {
    final name = _pathOf(await origin() ?? '').split('/').last;
    return 'kuhyx/${name.isEmpty ? root.name : name}';
  }

  /// The hashes that `git rev-list` gives for [range], new ones first.
  Future<List<String>> commits(String range, {required int most}) async =>
      pythonSplitLines(
        await git(['rev-list', '--max-count=$most', range]) ?? '',
      );

  /// The ids in the `Todo:` trailers of the last commit, each once.
  Future<List<String>> todoIds() async {
    const format = '--format=%(trailers:key=Todo,valueonly)';
    final trailers = await git(['log', '-1', format]) ?? '';
    return {
      for (final line in pythonSplitLines(trailers))
        ...pythonStrip(line).split(_space).take(1).where(_taskId.hasMatch),
    }.toList();
  }
}

final RegExp _space = pythonRegExp(r'\s+');

/// The path in an address, without `.git`.
String _pathOf(String address) {
  var url = pythonStrip(address).replaceFirst(RegExp(r'/+$'), '');
  if (url.endsWith('.git')) url = url.substring(0, url.length - 4);
  if (url.contains('://')) {
    var rest = url.replaceAll(RegExp(r'[\t\r\n]'), '');
    if (_scheme.matchAsPrefix(rest) case final scheme?) {
      rest = rest.substring(scheme.end);
    }
    if (rest.startsWith('//')) {
      rest = rest.replaceFirst(RegExp('^//[^/?#]*'), '');
    }
    return rest.replaceFirst(RegExp(r'[?#][^]*$'), '').replaceAll(_slashes, '');
  }
  final colon = url.indexOf(':');
  if (colon < 0 || url.startsWith('/')) return url;
  return url.substring(colon + 1).replaceAll(_slashes, '');
}

/// Owner and name in the address of a repo; null for a folder on this disk.
(String, String)? slugOf(String address) {
  if (!address.contains('://') &&
      (address.startsWith('/') || !address.contains(':'))) {
    return null;
  }
  final parts = _pathOf(address).split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length < 2) return null;
  return (parts[parts.length - 2], parts.last);
}
