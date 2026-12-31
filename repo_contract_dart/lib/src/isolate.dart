import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';

const Set<String> _skipped = {'node_modules', '.git'};

/// The names git knows in [repo]: tracked and new ones, not the ignored.
///
/// As bytes, one per character: a name need not be UTF-8.
Iterable<String> _gitNames(PythonPath repo) {
  final words = [
    '-C', repo.text, 'ls-files', '-z', //
    '--cached', '--others', '--exclude-standard',
  ];
  final git = Process.runSync('git', words, stdoutEncoding: latin1);
  if (git.exitCode != 0) {
    throw ProcessException('git', words, '${git.stderr}', git.exitCode);
  }
  // A set: git gives a file with a merge conflict more than once.
  return (git.stdout as String)
      .split('\x00')
      .toSet()
      .where((name) => name.isNotEmpty && !_skipped.contains(_top(name)))
      .where((name) => _file(repo, name).existsSync());
}

String _top(String name) => name.split('/').first;

File _file(PythonPath repo, String name) => File.fromRawPath(_raw(repo, name));

Uint8List _raw(PythonPath folder, String name) => Uint8List.fromList([
  ...utf8.encode('${folder.text}/'),
  ...latin1.encode(name),
]);

/// Everything in [repo], a folder before what is in it; true for a folder.
///
/// From find, as Dart reads a name that is not UTF-8 as another one.
Map<String, bool> _allNames(PythonPath repo) {
  final words = [
    repo.text, '-mindepth', '1', //
    '(', for (final name in _skipped) ...['-name', name, '-o'], '-false', ')',
    '-prune', '-o', '-printf', r'%y%P\0',
  ];
  final find = Process.runSync('find', words, stdoutEncoding: latin1);
  if (find.exitCode != 0) {
    throw ProcessException('find', words, '${find.stderr}', find.exitCode);
  }
  return {
    for (final line in (find.stdout as String).split('\x00'))
      if (line.isNotEmpty) line.substring(1): line.startsWith('d'),
  };
}

/// Fills the empty folder [copy] with what a build of [repo] needs.
///
/// The gate builds there: some sites are served from their own `dist`, and a
/// build in the repo would empty the live site and put work that is not done
/// on it. The copy has the files git knows, so no old `dist` comes along, and
/// a link to `node_modules`. Without git it has everything but that.
Future<void> populate(PythonPath repo, PythonPath copy) async {
  final names = <String>[];
  if (pathExists(repo / '.git')) {
    names.addAll(_gitNames(repo));
  } else {
    // An empty folder has no file to bring it along.
    for (final MapEntry(key: name, value: folder) in _allNames(repo).entries) {
      if (folder) {
        Directory.fromRawPath(_raw(copy, name)).createSync();
      } else {
        names.add(name);
      }
    }
  }
  // cp keeps the modes, the times and the links.
  final words = ['-0r', 'cp', '-dp', '--parents', '-t', copy.text, '--'];
  final cp = await Process.start('xargs', words, workingDirectory: repo.text);
  final said = cp.stderr.transform(const Utf8Decoder(allowMalformed: true));
  final wrong = said.join();
  cp.stdin.add(latin1.encode(names.map((name) => '$name\x00').join()));
  await cp.stdin.close();
  await cp.stdout.drain<void>();
  if (await cp.exitCode case final code when code != 0) {
    throw ProcessException('xargs', words, await wrong, code);
  }
  if (isFolder(repo / 'node_modules')) {
    Link((copy / 'node_modules').text).createSync((repo / 'node_modules').text);
  }
}
