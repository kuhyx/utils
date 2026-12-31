/// The installer, next to its Python twin for as long as that exists.
@TestOn('linux')
library;

import 'dart:io';

import 'package:dep_freshness/dep_freshness.dart';
import 'package:test/test.dart';

const String _templates = '../dep_freshness/templates';
const String _script = 'scripts/check_dependency_freshness.sh';
const String _config = '.pre-commit-config.yaml';
const String _local = '  - repo: local\n    hooks:\n      - id: a # why\n';
const String _remote =
    '  - repo: https://github.com/a/b\n    rev: v1\n    hooks:\n      - id: b\n';

/// The files a repo starts with, by what is special about it.
const Map<String, Map<String, String>> _repos = {
  'an empty repo': {},
  'a local block': {_config: 'repos:\n$_local'},
  'a remote block after the local one': {
    _config: '# text\nrepos:\n$_local\n$_remote',
  },
  'two local blocks': {_config: 'repos:\n$_local$_remote$_local$_remote'},
  'no last line end': {_config: 'repos:\n  - repo: local\n    hooks:'},
  'Windows line ends': {_config: 'repos:\r\n  - repo: local\r\n    hooks:\r\n'},
  'a hook that is there': {
    _config: 'repos:\n$_local      - id: dependency-freshness\n',
  },
  'an old script': {_script: '#!/bin/bash\n'},
  'the utils repo': {'dep_freshness/check.py': '', _script: 'the gate'},
};

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('dep_install'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Directory repo(String name, Map<String, String> files) {
    final root = Directory('${tmp.path}/$name')..createSync();
    for (final MapEntry(:key, :value) in files.entries) {
      File('${root.path}/$key')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(value);
    }
    return root;
  }

  Future<(int, String, String)> install(
    Directory root, [
    List<String> flags = const [],
    String? newest = '3.47.2',
  ]) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await runInstaller(
      [root.path, ...flags],
      templates: _templates,
      out: out,
      err: err,
      flutter: () async => newest,
    );
    return (code, '$out', '$err');
  }

  Map<String, String> filesOf(Directory root) => {
    for (final file in root.listSync(recursive: true).whereType<File>())
      file.path.substring(root.path.length):
          '${file.statSync().modeString()} ${file.readAsStringSync()}',
  };

  for (final MapEntry(key: name, value: files) in _repos.entries) {
    test('$name gets the same files as from Python', () async {
      final (mine, theirs) = (repo('mine', files), repo('theirs', files));
      for (final flags in const [
        ['--check'],
        <String>[],
        <String>[],
        ['--check'],
      ]) {
        final (code, out, err) = await install(mine, flags);
        final python = await Process.run('python3', [
          '-m', 'dep_freshness.install_main', theirs.path, ...flags, //
        ], workingDirectory: '..');
        expect((code, out), (python.exitCode, python.stdout), reason: err);
        expect(filesOf(mine), filesOf(theirs));
      }
    });
  }

  test('a config with no local block is left alone', () async {
    final root = repo('a', {_config: 'repos:\n$_remote'});
    final (code, _, err) = await install(root);
    expect(code, 1);
    expect(err, contains('no `  - repo: local` block'));
    expect(File('${root.path}/$_config').readAsStringSync(), endsWith(_remote));
  });

  test('a config that is no text is not replaced', () async {
    final root = repo('a', {});
    File('${root.path}/$_config').writeAsBytesSync([0xff, 0xfe]);
    await expectLater(install(root), throwsA(isA<FileSystemException>()));
    expect(File('${root.path}/$_config').readAsBytesSync(), [0xff, 0xfe]);
  });

  test('--fvm pins Flutter only where there is a pubspec', () async {
    final plain = repo('a', {});
    expect((await install(plain, ['--fvm'])).$2, isNot(contains('.fvmrc')));
    final app = repo('b', {'app/pubspec.yaml': 'name: a\n'});
    final (_, out, _) = await install(app, ['--fvm']);
    expect(out, endsWith('wrote: .fvmrc (flutter 3.47.2)\n'));
    final pin = File('${app.path}/.fvmrc').readAsStringSync();
    expect(pin, '{\n  "flutter": "3.47.2"\n}\n');
    expect(await install(app, ['--fvm']), (0, '', ''));
    final (code, _, err) = await install(app, ['--fvm'], null);
    expect(code, 1);
    expect(err, contains('.fvmrc left alone'));
    expect(File('${app.path}/.fvmrc').readAsStringSync(), pin);
  });

  test('wrong usage is refused', () async {
    for (final args in [
      <String>[],
      ['a', 'b'],
      ['a', '--no'],
    ]) {
      final err = StringBuffer();
      expect(await runInstaller(args, templates: _templates, err: err), 2);
      expect('$err', startsWith('usage: '));
    }
  });
}
