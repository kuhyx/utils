import 'package:dep_freshness/src/git_sources.dart';
import 'package:dep_freshness/src/net.dart';
import 'package:dep_freshness/src/pacman_repo.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';
import 'package:xml/xml.dart';

/// An object of a registry answer; none is empty, an odd one is no answer.
Map<Object?, Object?> _map(Object? value) => switch (value) {
  final Map<Object?, Object?> map => map,
  _ when !pythonTruthOf(value) => const {},
  _ => throw const Offline('the registry gave an odd answer'),
};

List<Object?> _list(Object? value) => switch (value) {
  final List<Object?> list => list,
  _ when !pythonTruthOf(value) => const [],
  _ => throw const Offline('the registry gave an odd answer'),
};

String? _text(Object? value) =>
    pythonTruthOf(value) ? pythonTextOf(value) : null;

/// The newest stable [name] of [ecosystem]; null when there is none.
///
/// Commits give all branch heads, a pacman repo gives `<version> <sha256>`.
/// Throws [Offline] when the registry cannot be asked.
Future<String?> fetchLatest(Net net, String ecosystem, String name) =>
    switch (ecosystem) {
      'pub' => _pub(net, name),
      'pypi' => _pypi(net, name),
      'npm' => _npm(net, name),
      'cargo' => _cargo(net, name),
      'gomod' => _goModule(net, name),
      'gittag' => tagLatest(net, name),
      'maven' => _maven(net, name),
      'gitcommit' => branchHeads(net, name),
      'pacman-repo' => pacmanLatest(net, name),
      'toolchain' => _toolchain(net, name),
      _ => Future.value(),
    };

Future<String?> _pub(Net net, String name) async {
  final answer = _map(await net.json('https://pub.dev/api/packages/$name'));
  final latest = _text(_map(answer['latest'])['version']);
  if (latest != null && newestStable([latest]) != null) return latest;
  return reference([
    for (final entry in _list(answer['versions']))
      _text(_map(entry)['version']),
  ]);
}

final RegExp _archive = RegExp(r'(?:\.tar\.gz|\.zip|\.whl|\.tar\.bz2|\.egg)$');

/// The JSON of the simple index: only it tells which files were pulled back.
Future<String?> _pypi(Net net, String name) async {
  final answer = _map(
    await net.json(
      'https://pypi.org/simple/$name/',
      accept: 'application/vnd.pypi.simple.v1+json',
    ),
  );
  final versions = _list(answer['versions']).map(pythonTextOf).toList();
  final declared = versions.toSet();
  final live = <String>{};
  for (final file in _list(answer['files']).map(_map)) {
    if (pythonTruthOf(file['yanked'])) continue;
    final parts = pythonTextOf(
      file['filename'] ?? '',
    ).replaceFirst(_archive, '').split('-');
    live.addAll(parts.skip(1).where(declared.contains).take(1));
  }
  return reference(live.isEmpty ? versions : versions.where(live.contains));
}

/// `latest` counts only when it is stable: some point it at an `-rc`.
Future<String?> _npm(Net net, String name) async {
  final answer = _map(
    await net.json(npmUrl(name), accept: 'application/vnd.npm.install-v1+json'),
  );
  final tag = _text(_map(answer['dist-tags'])['latest']);
  if (tag != null && !isPrerelease(tag)) return tag;
  return reference(_map(answer['versions']).keys.map(pythonTextOf));
}

/// Where the npm registry describes [name].
String npmUrl(String name) =>
    'https://registry.npmjs.org/${name.replaceAll('/', '%2f')}';

/// `max_stable_version`, as `max_version` can be a pre-release.
Future<String?> _cargo(Net net, String name) async {
  final answer = _map(await net.json('https://crates.io/api/v1/crates/$name'));
  final stable = _text(_map(answer['crate'])['max_stable_version']);
  if (stable != null) return stable;
  return reference([
    for (final version in _list(answer['versions']).map(_map))
      if (!pythonTruthOf(version['yanked'])) _text(version['num']),
  ]);
}

Future<String?> _goModule(Net net, String name) async {
  final answer = _map(
    await net.json('https://proxy.golang.org/${name.toLowerCase()}/@latest'),
  );
  final version = _text(answer['Version']) ?? '';
  if (version.isEmpty ||
      version.contains('+incompatible') ||
      isPrerelease(version)) {
    return null;
  }
  return version.replaceFirst(RegExp('^v+'), '');
}

// Google first: AndroidX is only there. All are asked, as an artifact can
// have old releases in one of them and the new ones in another.
const List<String> _mavenRepos = [
  'https://dl.google.com/dl/android/maven2/',
  'https://repo1.maven.org/maven2/',
  'https://plugins.gradle.org/m2/',
];

Future<String?> _maven(Net net, String name) async {
  final at = name.indexOf(':');
  if (at < 1 || at == name.length - 1) return null;
  final path =
      '${name.substring(0, at).replaceAll('.', '/')}/'
      '${name.substring(at + 1)}/maven-metadata.xml';
  Future<List<String>> versions(String repo) async =>
      mavenVersions(await net.text('$repo$path') ?? '');
  final seen = [for (final repo in _mavenRepos) ...await versions(repo)];
  if (seen.isEmpty) {
    // JitPack asks for a token here, but its versions are the tags on GitHub.
    // What it has under another group it still lists.
    seen.addAll(
      name.startsWith(jitpackPrefix)
          ? await githubTags(net, name)
          : await versions('https://jitpack.io/'),
    );
  }
  return reference(seen) ?? newestPerGeneration(seen);
}

/// Every `<version>` of a `maven-metadata.xml`; none when it is no XML.
List<String> mavenVersions(String xml) {
  try {
    return [
      for (final node in XmlDocument.parse(xml).descendantElements)
        if (node.name.qualified == 'version')
          if (node.innerText.trim() case final text when text.isNotEmpty) text,
    ];
  } on XmlException {
    return const [];
  }
}

final RegExp _cpython = RegExp(r'^Python (\d+\.\d+\.\d+)$');

Future<String?> _toolchain(Net net, String name) async {
  switch (name) {
    case 'flutter' || 'dart':
      final (flutter, dart) = await flutterLatest(net);
      return name == 'dart' ? dart : flutter;
    case 'node':
      // The long-term line: every repo and this machine build with it.
      final all = _list(await net.json('https://nodejs.org/dist/index.json'));
      return newestStable([
        for (final release in all.map(_map))
          if (pythonTruthOf(release['lts'])) _text(release['version']),
      ]);
    case 'python':
      final all = _list(
        await net.json(
          'https://www.python.org/api/v2/downloads/release/'
          '?is_published=true&pre_release=false',
        ),
      );
      return newestStable([
        for (final release in all.map(_map))
          if (!pythonTruthOf(release['pre_release']))
            // The feed also has "Python install manager 26.4".
            _cpython.firstMatch(_text(release['name']) ?? '')?[1],
      ]);
    case 'gradle':
      final now = _map(
        await net.json('https://services.gradle.org/versions/current'),
      );
      return newestStable([_text(now['version'])]);
  }
  return null;
}

/// The newest stable Flutter, and the Dart in it.
Future<(String?, String?)> flutterLatest(Net net) async {
  final answer = _map(
    await net.json(
      'https://storage.googleapis.com/flutter_infra_release/releases/'
      'releases_linux.json',
    ),
  );
  final hash = _map(answer['current_release'])['stable'];
  final stable = _list(
    answer['releases'],
  ).map(_map).where((release) => release['channel'] == 'stable').toList();
  for (final release in stable) {
    if (release['hash'] == hash) {
      return (_text(release['version']), _text(release['dart_sdk_version']));
    }
  }
  return (newestStable([for (final r in stable) _text(r['version'])]), null);
}
