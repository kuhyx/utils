@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:feedback_inbox/feedback_inbox.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory root;
  late Paths paths;
  late MemoryTodo todo;
  late StringBuffer said;

  setUp(() {
    root = Directory.systemTemp.createTempSync('feedback_inbox');
    paths = Paths.under(root);
    todo = MemoryTodo();
    said = StringBuffer();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<int> run(List<String> arguments, {int Function()? systemctl}) =>
      runInbox(
        arguments,
        paths: paths,
        todo: todo,
        systemctl: (_) async => systemctl?.call() ?? 0,
        out: said,
        err: said,
      );

  test('a bundle becomes one task', () async {
    final bundle = makeBundle(paths);
    expect(await run(['run', '--wait', '0']), 0);
    expect(todo.log, [
      'add kuhyx/my-game | my-game feedback: Too dark',
      'update t1 | my-game feedback: Too dark',
    ]);
    expect('$said', 'INFO imported ${bundle.path} t1\n');
    final marker = File('${bundle.path}/.inbox-imported.json');
    expect(jsonDecode(marker.readAsStringSync()), {
      'task_id': 't1',
      'title': 'my-game feedback: Too dark',
      'due': '2026-11-21T10:00:00',
      'merged': false,
      'format': 2,
    });

    expect(await run(['run', '--wait', '0']), 0);
    expect(todo.log, hasLength(2));
  });

  test('a refused task is tried again, a refused title too', () async {
    makeBundle(paths);
    todo.refusals = ['down', null, 'down'];
    expect(await run(['run', '--wait', '0']), 1);
    expect('$said', endsWith(': down\n'));
    expect(await run(['run', '--wait', '0']), 1);
    expect('$said', endsWith(': update: down\n'));
    expect(await run(['run', '--wait', '0']), 0);
    expect(todo.log.map((line) => line.split(' ').first), ['add', 'update']);
  });

  test('a run waits for the rest of a bundle', () async {
    final bundle = makeBundle(paths, report: null);
    final results = runSettled(
      paths.data,
      Importer(todo, paths.sources),
      const Duration(seconds: 20),
      pause: const Duration(milliseconds: 5),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final report = File('${bundle.path}/part')..writeAsStringSync('{}');
    age(report);
    report.renameSync('${bundle.path}/report.json');
    expect((await results).single.outcome, Outcome.imported);
  });

  test('two runs at once make one task', () async {
    makeBundle(paths);
    expect(
      await Future.wait([
        run(['run', '--wait', '0']),
        run(['run', '--wait', '0']),
      ]),
      [0, 0],
    );
    expect(todo.log, hasLength(2));
  });

  test('a run waits for the lock of the Python twin', () async {
    makeBundle(paths);
    paths.lock.createSync(recursive: true);
    final holder = await Process.start('flock', [
      paths.lock.path,
      ...['sh', '-c', 'echo held; read -r _'],
    ]);
    await holder.stdout.first;
    final done = run(['run', '--wait', '0']);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(todo.log, isEmpty);
    holder.stdin.writeln();
    expect(await done, 0);
    expect(todo.log, hasLength(2));
  });

  test('a day that there is none of stops only its own bundle', () async {
    makeBundle(paths, stamp: '2026-02-30T10-00-00-000');
    makeBundle(paths);
    expect(await run(['run', '--wait', '0']), 1);
    expect('$said', contains('no such time: 2026-02-30T10-00-00'));
    expect(todo.log, hasLength(2));
  });

  test('the change to summer time does not move the reminder', () {
    const report = (note: '', game: 'g', combo: '');
    final draft = buildTask('r', '2026-03-28T02-30-00-000', '## x', report);
    expect(draft.due, '2026-03-29T10:00:00');
    expect(draft.title, 'r feedback: g 02:30');
  });

  test('sync is tried again after systemd refused it', () async {
    makeBundle(paths);
    expect(await run(['sync'], systemctl: () => 1), 1);
    expect('$said', contains('sync failed'));
    expect(await run(['sync']), 0);
    expect('$said', endsWith('INFO watch list rewritten\n'));
    expect(await run(['sync'], systemctl: () => 1), 0);
    expect('$said', endsWith('INFO watch list unchanged\n'));
  });

  test('wrong words on the command line give the usage', () async {
    for (final arguments in [
      <String>[],
      ['go'],
      ['run', 'x'],
      ['run', '--wait', 'x'],
      ['sync', '--wait', '1'],
    ]) {
      said.clear();
      expect(await run(arguments), 2, reason: '$arguments');
      expect('$said', contains('usage: feedback-inbox'));
    }
    expect(await run(['--help']), 0);
    expect('$said', contains('kuhy'));
  });
}
