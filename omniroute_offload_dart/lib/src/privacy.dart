import 'dart:convert';
import 'dart:io';

import 'package:omniroute_offload/src/process.dart';
import 'package:omniroute_offload/src/whole.dart';
import 'package:python_compat/python_compat.dart';

const int _dayOfSeconds = 86400;
const List<String> _deniedFolders = [
  '.ssh',
  '.config',
  '.gnupg',
  '.aws',
  '.claude',
];
const List<String> _deniedNames = [
  '.env',
  '.env.*',
  '*.pem',
  '*.key',
  'id_rsa*',
  'id_ed25519*',
  'id_ecdsa*',
  '*secret*',
  '*credential*',
  '*.p12',
  '*.pfx',
  '*.keystore',
  '*.jks',
  '.netrc',
];
final RegExp _secret = RegExp(
  'sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}'
  '|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}'
  '|-----BEGIN [A-Z ]*PRIVATE KEY-----|AIza[0-9A-Za-z_-]{35}'
  '|xox[abprs]-[A-Za-z0-9-]{10,}',
);
final RegExp _github = pythonRegExp(
  r'github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?/?$',
);

/// Why [text] may not go out: it holds something like a credential. Nothing
/// turns this check off.
String? secretRefusal(String text) {
  final hit = _secret.firstMatch(text)?[0];
  return hit == null
      ? null
      : 'looks like a credential (${hit.substring(0, 8)}...)';
}

/// `owner/name` of a GitHub [remote].
String? githubSlug(String remote) =>
    _github.firstMatch(pythonStrip(remote))?[1];

/// What may be sent to the free models, which log and maybe train on it.
///
/// A file may go out if it lies in a public GitHub repo, or in a temporary
/// folder or `/var/log`, and is not named like a secret. What cannot be found
/// out counts as a no.
class Privacy {
  /// The rules for the user of [environment]; [scratch] replaces the folders
  /// whose files may go out without a repo.
  Privacy({Map<String, String>? environment, List<String>? scratch})
    : _environment = {...environment ?? Platform.environment, 'LC_ALL': 'C'},
      _scratch =
          scratch ?? ['/tmp', '/var/log', Directory.systemTemp.absolute.path];

  final Map<String, String> _environment;
  final List<String> _scratch;

  String get _home => _environment['HOME']!;

  File get _cache => File('$_home/.cache/omniroute_offload/visibility.json');

  /// Why the file or folder at [path] may not go out; null if it may.
  Future<String?> fileRefusal(String path) async {
    final real = resolved(path);
    if (_deniedNames.any((glob) => fnmatch(PythonPath(real).name, glob))) {
      return '$real: secret-shaped file name';
    }
    for (final folder in _deniedFolders) {
      if (_isIn(real, '$_home/$folder')) return '$real: under ~/$folder';
    }
    final Said repo;
    try {
      repo = await _git(_folderOf(real), ['rev-parse', '--show-toplevel']);
    } on Exception catch (error) {
      return '$real: cannot ask git: $error';
    }
    if (repo.code == 0 && repo.out.isNotEmpty) {
      return await _repoRefusal(repo.out);
    }
    if (!repo.err.contains('not a git repository')) {
      return '$real: git does not say whose it is: ${repo.err}';
    }
    return _scratch.any((root) => _isIn(real, PythonPath(root).text))
        ? null
        : '$real: not in a public repo, /tmp, /var/log or the temp dir';
  }

  Future<Said> _git(String folder, List<String> arguments) =>
      run('git', ['-C', folder, ...arguments], environment: _environment);

  Future<String?> _repoRefusal(String repo) async {
    final remote = await _git(repo, ['remote', 'get-url', 'origin']);
    final slug = remote.code == 0 ? githubSlug(remote.out) : null;
    if (slug == null) return '$repo: repo has no GitHub origin';
    final visibility = await _visibilityOf(slug);
    return visibility == 'PUBLIC'
        ? null
        : '$repo: $slug is ${visibility ?? 'unknown (gh failed)'}';
  }

  /// The answer of GitHub, kept for a day.
  Future<String?> _visibilityOf(String slug) async {
    final now = secondsOf(DateTime.now());
    if (_readCache()[slug] case {
      'visibility': final String known,
      'at': final num at,
    } when now - at < _dayOfSeconds) {
      return known;
    }
    final visibility = await _askGitHub(slug);
    if (visibility == null) return null;
    // Read again: another session may have written while GitHub was asked.
    final cache = _readCache()..[slug] = {'visibility': visibility, 'at': now};
    try {
      writeWhole(_cache, pythonJsonEncode(cache));
    } on FileSystemException {
      // Without the cache the next call asks GitHub again.
    }
    return visibility;
  }

  Map<String, Object?> _readCache() {
    try {
      final data = pythonJsonDecode(pythonReadText(_cache.path) ?? '{}');
      return data is Map<String, Object?> ? data : {};
    } on FormatException {
      return {};
    }
  }

  Future<String?> _askGitHub(String slug) async {
    try {
      final said = await run(
        'gh',
        ['repo', 'view', slug, '--json', 'visibility'],
        environment: _environment,
        limit: const Duration(seconds: 15),
      );
      if (said.code != 0) return null;
      return switch (jsonDecode(said.out)) {
        {'visibility': final String visibility} => visibility,
        _ => null,
      };
    } on Exception {
      return null;
    }
  }
}

/// Python's `Path(path).resolve()`: links are followed as far as the path is
/// there. A link to nothing stays: nothing can be read through it.
String resolved(String path) {
  final absolute = path.startsWith('/')
      ? path
      : '${Directory.current.path}/$path';
  try {
    return File(absolute).resolveSymbolicLinksSync();
  } on FileSystemException {
    final cut = absolute.lastIndexOf('/');
    if (cut <= 0) return absolute;
    final parent = resolved(absolute.substring(0, cut));
    return switch (absolute.substring(cut + 1)) {
      '' || '.' => parent,
      '..' => Directory(parent).parent.path,
      final name => parent == '/' ? '/$name' : '$parent/$name',
    };
  }
}

bool _isIn(String path, String folder) =>
    path == folder || path.startsWith('$folder/');

/// The folder at or above [path] that is there.
String _folderOf(String path) {
  var folder = Directory(path);
  while (!folder.existsSync()) {
    folder = folder.parent;
  }
  return folder.path;
}
