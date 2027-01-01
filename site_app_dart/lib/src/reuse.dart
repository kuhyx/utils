import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/tools.dart';

const Set<String> _notWeb = {
  'test', 'integration_test', 'android', 'ios', 'linux', 'macos', //
  'windows',
};
final RegExp _version = pythonRegExp(r'^version:.*$', multiLine: true);

/// The SHA-256 of [text], in hex.
String digestOf(String text) => '${sha256.convert(utf8.encode(text))}';

/// The SHA-256 of the file [path], in hex.
String digestOfFile(PythonPath path) =>
    '${sha256.convert(File(path.text).readAsBytesSync())}';

Future<String> _git(
  PythonPath repo,
  List<String> arguments, [
  Map<String, String>? environment,
]) async {
  final said = await ask('git', [
    '-C', repo.text, ...arguments, //
  ], environment: environment);
  if (said.code != 0) throw Refused('git failed: ${said.errors}');
  return pythonStrip(utf8.decode(said.bytes));
}

/// Whether `flutter build web` does not read [path].
bool _unread(PythonPath path, Map<PythonPath, String> packages) {
  for (final MapEntry(key: home, value: pubspec) in packages.entries) {
    final inner = path.relativeTo(home)?.parts;
    if (inner == null) continue;
    if (inner.length > 1 && _notWeb.contains(inner.first)) return true;
    if (inner.length == 1 &&
        path.suffix == '.md' &&
        !pubspec.contains(path.name)) {
      return true;
    }
  }
  return false;
}

/// The files that a Flutter web build can depend on, as text; empty when this
/// is no Flutter repo.
///
/// Such a build takes minutes, so what it never reads is left out: the tests,
/// the folders of other platforms, the docs next to a pubspec, and the
/// `version:` line, which the commit hooks bump.
Future<String> _flutterInputs(
  PythonPath repo,
  Map<String, String> environment,
) async {
  final rows = await _git(repo, ['ls-files', '-s', '-z'], environment);
  final files = <PythonPath, String>{};
  for (final row in rows.split('\x00')) {
    final tab = row.indexOf('\t');
    if (tab > 0) {
      files[PythonPath(row.substring(tab + 1))] = row.substring(0, tab);
    }
  }
  final packages = {
    for (final path in files.keys)
      if (path.name == 'pubspec.yaml')
        path.parent: needText(repo / path.text).replaceAll(_version, ''),
  };
  if (packages.isEmpty) return '';
  final read = files.keys.where((path) => !_unread(path, packages)).toList()
    ..sort((a, b) => a.compareTo(b));
  return read
      .map((path) {
        final own = path.name == 'pubspec.yaml';
        return '${path.text} ${own ? packages[path.parent] : files[path]}';
      })
      .join('\n');
}

/// What the build of [app] depends on: the content of the working tree, the
/// command and the name. Empty when git cannot say.
///
/// A commit of the same content keeps it. What git ignores or what lies
/// outside the repo is not in it.
Future<String> buildKey(Place place, PythonPath repo, SiteApp app) async {
  const where = ['rev-parse', '--path-format=absolute', '--git-path'];
  try {
    final index = await _git(repo, [...where, 'index']);
    final objects = await _git(repo, [...where, 'objects']);
    final tree = await withScratch('site-key-', (folder) async {
      // A throwaway index and object store: the repo's own stay as they are.
      final environment = {
        ...place.environment,
        'GIT_INDEX_FILE': '${folder.text}/index',
        'GIT_OBJECT_DIRECTORY': folder.text,
        'GIT_ALTERNATE_OBJECT_DIRECTORIES': objects,
      };
      final own = File(index);
      if (own.existsSync()) {
        // With its time: by that git knows which files it must read again.
        own
            .copySync('${folder.text}/index')
            .setLastModifiedSync(own.lastModifiedSync());
      }
      await _git(repo, ['add', '-A'], environment);
      final inputs = await _flutterInputs(repo, environment);
      if (inputs.isNotEmpty) return inputs;
      return await _git(repo, ['write-tree'], environment);
    });
    return digestOf([tree, app.name, app.build, app.dist].join('\x00'));
  } on Refused {
    return '';
  } on IOException {
    return '';
  } on FormatException {
    return '';
  }
}

/// A cheap fingerprint of the output folder [dist]: names, sizes, times.
///
/// The times come from `find`: those of Dart have no nanoseconds.
Future<String> listingOf(PythonPath dist) async {
  final rows = <(String, int, int)>[];
  if (Directory(dist.text).existsSync()) {
    final said = await ask('find', [
      '${dist.text}/', '-mindepth', '1', //
      '-printf', r'%P\0%s\0%T@\0',
    ]);
    if (said.code != 0) throw Refused('find failed: ${said.errors}');
    final words = textOf(said).split('\x00');
    for (var at = 0; at + 2 < words.length; at += 3) {
      final [seconds, part] = words[at + 2].split('.');
      final nanoseconds =
          int.parse(seconds) * 1000000000 + int.parse(part.substring(0, 9));
      rows.add((words[at], int.parse(words[at + 1]), nanoseconds));
    }
  }
  rows.sort((a, b) => compareByCodePoint(a.$1, b.$1));
  return digestOf(
    pythonJsonEncode([
      for (final (name, size, time) in rows) [name, size, time],
    ]),
  );
}

/// What a browser verdict depends on: the output and the code in [tools] that
/// stages and checks it.
Future<String> proofOf(PythonPath dist, List<PythonPath> tools) async =>
    digestOf([await listingOf(dist), ...tools.map(digestOfFile)].join('\x00'));

/// What is known of the last build and the last browser check of an app, so
/// that `--check`, commit, publish is one build and one check.
class Stamps {
  /// The stamps of [app] in [repo].
  Stamps(Place place, PythonPath repo, this.app)
    : _dist = distOf(repo, app),
      _stem =
          '${place.cache.text}/.builds/'
          '${app.name}-${digestOf(repo.text).substring(0, 12)}';

  /// The app.
  final SiteApp app;
  final PythonPath _dist;
  final String _stem;

  Map<String, Object?>? _read(String kind) {
    final text = pythonReadText('$_stem$kind');
    if (text == null) return null;
    try {
      final seen = pythonJsonDecode(text);
      return seen is Map<String, Object?> ? seen : null;
    } on FormatException {
      return null;
    }
  }

  void _write(String kind, Map<String, Object?> seen) {
    final file = File('$_stem$kind')..parent.createSync(recursive: true);
    replaceFile(PythonPath(file.path), utf8.encode(pythonJsonEncode(seen)));
  }

  /// Whether the output is still the build of exactly the inputs [key].
  Future<bool> fits(String key) async {
    final seen = _read('.json');
    return key.isNotEmpty &&
        seen != null &&
        seen.length == 2 &&
        seen['key'] == key &&
        seen['dist'] == await listingOf(_dist);
  }

  /// Remembers that the output is the build of the inputs [key].
  Future<void> recordBuild(String key) async {
    if (key.isEmpty) return;
    _write('.json', {'key': key, 'dist': await listingOf(_dist)});
  }

  /// The verdict of the check that passed with [proof], as long as its
  /// screenshot [card] is there.
  Map<String, Object?>? verdict(String proof, PythonPath card) {
    final seen = _read('.pass');
    if (seen == null || seen['proof'] != proof || !isFile(card)) return null;
    if (seen['card'] != digestOfFile(card)) return null;
    final verdict = seen['verdict'];
    return verdict is Map<String, Object?> ? verdict : null;
  }

  /// Remembers a browser check that passed.
  void recordPass(
    String proof,
    PythonPath card,
    Map<String, Object?> verdict,
  ) => _write('.pass', {
    'proof': proof,
    'card': digestOfFile(card),
    'verdict': verdict,
  });
}
