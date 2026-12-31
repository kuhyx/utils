import 'dart:io';

import 'package:md_naming/md_naming.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

String? why(String path) =>
    violationOf(PythonPath(path), cwd: PythonPath('/r'));

void main() {
  test('three namespaces, and no TODO file', () {
    for (final name in [
      'README.md', 'CLAUDE.md', 'CLAUDE-extra.md', 'DOCS-x.md', 'DOCS.md', //
      'README.markdown', 'a.txt', 'TODO-x.txt', 'script.py',
    ]) {
      expect(why(name), isNull, reason: name);
    }
    for (final name in [
      'notes.md', 'readme.md', 'Readme.md', 'design.md', 'MIGRATION.md', //
      'refactor_claude_todo.md', 'my-TODO.md', 'README.MD',
    ]) {
      expect(why(name), contains('must start with'), reason: name);
    }
    for (final name in ['TODO.md', 'TODO-a.md', 'sub/TODO-b.markdown']) {
      expect(why(name), todoBanned, reason: name);
    }
  });

  test('what others name is left alone', () {
    for (final path in [
      '/r/node_modules/x.md', '/r/build/x.md', '/v/warriorjs/docs/x.md', //
      '/a/2026-07-05-screen-locker-backup-200741/x.md',
      '/s/todo/.agents/skills/a/x.md', '/r/.github/x.md', '/r/.hippo/m.md',
      '/r/.projectmem/plan.md', '/r/ios/Runner/x.md', '/r/generated/x.md',
      '/r/SKILL.md', '/r/CONTRIBUTING.md', '/r/THIRD_PARTY_NOTICES.md',
      '/home/kuhy/.nvm/x.md', '/home/kuhy/.oh-my-zsh/x.md',
    ]) {
      expect(why(path), isNull, reason: path);
    }
    for (final path in ['/r/buildings/x.md', '/s/todo/docs/x.md']) {
      expect(why(path), isNotNull, reason: path);
    }
  });

  group('the command', () {
    late Directory repo;
    late StringBuffer err;
    setUp(() {
      repo = Directory.systemTemp.createTempSync('md_naming');
      Process.runSync('git', ['init', '-q', repo.path]);
      err = StringBuffer();
    });
    tearDown(() => repo.deleteSync(recursive: true));
    void write(String name, [String text = '# x\n']) =>
        File('${repo.path}/$name')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
    Future<int> run(List<String> args) =>
        runMdNaming(args, out: StringBuffer(), err: err, cwd: repo.path);

    test('a clean tree says nothing', () async {
      write('README.md');
      write('DOCS-a.md');
      Directory('${repo.path}/notes.md').createSync();
      Link('${repo.path}/link.md').createSync('README.md');
      expect(await run(['--all']), 0);
      expect(await run(['notes.md', 'missing.md']), 0);
      expect(err.toString(), isEmpty);
    });

    test('wrong names, sorted; an ignored file passes', () async {
      write('z.md');
      write('a/TODO-a.md');
      write('é.md');
      write('.gitignore', 'é.md\n');
      expect(await run(['--all']), 1);
      expect(
        err.toString(),
        startsWith(
          'Markdown-naming gate FAILED: 2 problem(s)\n\n'
          '  ${repo.path}/a/TODO-a.md: $todoBanned\n  ${repo.path}/z.md: ',
        ),
      );
      err.clear();
      expect(await run(['z.md', 'é.md']), 1);
      expect(err.toString(), contains('1 problem(s)\n\n  z.md: name must'));
    });

    test('bad usage', () async {
      expect(await run([]), 2);
      expect(await run(['--al', 'z.md']), 2);
    });
  });
}
