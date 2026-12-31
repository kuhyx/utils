import 'package:dep_freshness/src/net.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';

/// The group of what JitPack builds from GitHub.
const String jitpackPrefix = 'com.github.';
const String _utils = 'github.com/kuhyx/utils';
final RegExp _tag = RegExp(r'refs/tags/([A-Za-z0-9_.-]+)-v([0-9]\S*)$');
final RegExp _slashes = RegExp(r'^/+|/+$');
// The host and the path, as written: `Uri` would escape letters of the path.
final RegExp _address = RegExp(
  r'^[A-Za-z][A-Za-z0-9+.-]*://(?:[^/?#]*@)?([^/:?#]+)(?::\d*)?([^?#]*)',
);

/// The dep name of [package], taken from the git repo at [url].
///
/// From `kuhyx/utils` it is the bare name. From another repo it is
/// `<host>/<owner>/<repo>:<package>`, as the resolver sees only the name.
String tagName(String url, String package) {
  final parts = _address.firstMatch(pythonStrip(url));
  if (parts == null) return package;
  var path = parts[2]!.replaceAll(_slashes, '');
  if (path.endsWith('.git')) path = path.substring(0, path.length - 4);
  if (!path.contains('/')) return package;
  final source = '${parts[1]!.toLowerCase()}/$path';
  return source.toLowerCase() == _utils ? package : '$source:$package';
}

/// The highest `<package>-vX.Y.Z` tag of the repo in [name].
Future<String?> tagLatest(Net net, String name) async {
  final at = name.lastIndexOf(':');
  final source = at < 1 ? _utils : name.substring(0, at);
  final lines = await net.lsRemote('https://$source', ['--tags', '--refs']);
  return reference([
    for (final match in lines.map(_tag.firstMatch).nonNulls)
      if (match[1] == name.substring(at + 1)) match[2],
  ]);
}

/// The `owner/repo` of a JitPack coordinate: `com.github.owner:repo` or
/// `com.github.owner.repo:module`.
String? jitpackRepo(String name) {
  final at = name.indexOf(':');
  if (at < 0 || at == name.length - 1 || !name.startsWith(jitpackPrefix)) {
    return null;
  }
  if (at < jitpackPrefix.length) return null;
  final parts = name.substring(jitpackPrefix.length, at).split('.');
  if (parts.first.isEmpty) return null;
  final named = parts.length > 1 && parts[1].isNotEmpty;
  return '${parts.first}/${named ? parts[1] : name.substring(at + 1)}';
}

/// Every tag of the GitHub repo behind a JitPack coordinate.
Future<List<String>> githubTags(Net net, String name) async {
  final repo = jitpackRepo(name);
  if (repo == null) return const [];
  const mark = 'refs/tags/';
  return [
    for (final line in await net.lsRemote('https://github.com/$repo', [
      '--tags',
      '--refs',
    ]))
      if (line.contains(mark))
        line.substring(line.lastIndexOf(mark) + mark.length),
  ];
}

/// Every branch head of a JitPack source, the default branch first.
///
/// A commit pin is current when any branch ends in it.
Future<String?> branchHeads(Net net, String name) async {
  final repo = jitpackRepo(name);
  if (repo == null) return null;
  String? main;
  final heads = <String>[];
  for (final line in await net.lsRemote('https://github.com/$repo')) {
    final [sha, ...rest] = line.split('\t');
    final ref = rest.join('\t').trim();
    if (ref == 'HEAD') main = sha.trim();
    if (ref.startsWith('refs/heads/')) heads.add(sha.trim());
  }
  final ordered = [?main, ...heads.where((head) => head != main)];
  return ordered.isEmpty ? null : ordered.join(' ');
}
