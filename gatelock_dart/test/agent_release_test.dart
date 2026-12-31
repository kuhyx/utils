@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:gatelock/src/posix.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late Directory dir;
  late Arbiter lock;
  late List<String> lines;
  late List<String> shown;
  late DateTime now;
  setUp(() {
    dir = tempFolder();
    lines = [];
    shown = [];
    now = DateTime.now().add(const Duration(minutes: 5));
    lock = Arbiter(
      'diet',
      100,
      grab: 'global',
      disableVt: true, //
      runtimeDir: dir,
      warn: ignore,
    );
    addTearDown(lock.release);
  });

  /// A tree in which this process runs under [exe] and began at [start].
  ProcTable procs({String exe = '/c/versions/2.1', DateTime? start}) {
    final root = Directory('${dir.path}/proc')..createSync();
    File('${root.path}/stat').writeAsStringSync('btime 0\n');
    void add(int id, int parent, String exe) {
      Directory('${root.path}/$id').createSync();
      final at = start ?? now.subtract(const Duration(minutes: 1));
      File('${root.path}/$id/stat').writeAsStringSync(
        '$id (x) S $parent ${List.filled(17, 0).join(' ')} '
        '${at.millisecondsSinceEpoch ~/ 1000} 0\n',
      );
      Link('${root.path}/$id/exe').createSync(exe);
    }

    add(pid, 2, '/usr/bin/dart');
    add(2, 1, exe);
    return ProcTable(root: root.path, claudeDir: '/c/versions', ticks: 1);
  }

  Future<int> run({
    ProcTable? table,
    Future<String> Function(int, Duration, Future<void>)? owner,
    void Function()? onNap,
    Future<void>? stop,
    List<String> args = const [
      '--reason',
      'a test of the drill',
      '--minutes=2',
    ],
  }) => agentReleaseMain(
    args,
    say: lines.add,
    complain: lines.add,
    stop: stop,
    env: ReleaseEnv(
      claims: Directory('${dir.path}/claims'),
      log: File('${dir.path}/log/releases.jsonl'),
      procs: table ?? procs(),
      journal: ignore,
      notify: (title, body) => shown.add('$title|$body'),
      clock: () => now,
      sleep: (nap) async {
        now = now.add(nap);
        onNap?.call();
      },
      waitForOwner: owner ?? (_, _, _) async => 'its test process exited',
    ),
  );

  List<Object?> events() => [
    for (final line in File('${dir.path}/log/releases.jsonl').readAsLinesSync())
      (jsonDecode(line) as Map)['event'],
  ];

  test('without a lock, or a held grab, there is nothing to release', () async {
    expect(await run(), kExitFree);
    lock.publish();
    expect(await run(table: ProcTable()), kExitPending);
    expect(lines, ['free: no lock is up', 'pending: diet up but no grab held']);
  });

  test('the lock steps back and comes back after the test', () async {
    lock
      ..publish()
      ..setGrabHeld(held: true);
    final table = procs();
    late List<String> during;
    final code = await run(
      table: table,
      onNap: () => lock.setGrabHeld(held: false),
      owner: (owner, cap, _) async {
        expect((owner, cap), (parentPid(), const Duration(minutes: 2)));
        during = [
          for (final claim in honoured(
            lock.live(),
            procs: table,
            now: now.millisecondsSinceEpoch / 1000,
          ))
            claim.app,
        ];
        now = now.add(const Duration(seconds: 90));
        return 'done';
      },
    );
    expect(code, 0);
    expect(during, [kAgentApp, 'diet']);
    expect(lines, ['released: diet (rank 100) for at most 2 min']);
    expect(events(), ['start', 'end']);
    expect(shown.last, '🔒 diet|1.5 min');
    expect(lock.live().single.app, 'diet');
  });

  test('a lock that does not step back is reported', () async {
    lock
      ..publish()
      ..setGrabHeld(held: true);
    expect(await run(), kExitStuck);
    expect(lock.live(), hasLength(1));
  });

  test('without an agent, or begun before the lock, it is refused', () async {
    lock
      ..publish()
      ..setGrabHeld(held: true);
    expect(await run(table: procs(exe: '/usr/bin/zsh')), kExitRefused);
    Directory('${dir.path}/proc').deleteSync(recursive: true);
    expect(await run(table: procs(start: DateTime(2026))), kExitRefused);
    expect(lines.first, contains('not run by a Claude agent'));
    expect(lines.last, contains('never armed ahead of a lock'));
    expect(events(), ['refused', 'refused']);
    expect(lock.live(), hasLength(1));
  });

  test('a stop gives the lock back at once', () async {
    lock
      ..publish()
      ..setGrabHeld(held: true);
    final stop = Completer<void>();
    final code = await run(
      stop: stop.future,
      onNap: () => lock.setGrabHeld(held: false),
      owner: (_, cap, stopping) {
        stop.complete();
        return waitForProcess(pid, cap, stopping);
      },
    );
    expect(code, 0);
    expect(events(), ['start', 'end']);
    expect(lock.live(), hasLength(1));
  });

  test('bad arguments are refused before anything happens', () async {
    for (final args in [
      <String>[],
      ['--reason', 'short'],
      ['--reason'],
      ['--reason', 'long enough reason', '--minutes', 'nan'],
      ['--reason', 'long enough reason', '--minutes', '-1'],
      ['--reason', 'long enough reason', '--force'],
    ]) {
      expect(await run(args: args, table: ProcTable()), kExitRefused);
    }
    expect(lines, everyElement(contains('error: ')));
  });

  test('the wait ends with the process or with the time', () async {
    final never = Completer<void>().future;
    final child = await Process.start('sleep', ['0.3']);
    expect(
      await waitForProcess(child.pid, const Duration(seconds: 20), never),
      'its test process exited',
    );
    expect(
      await waitForProcess(pid, const Duration(milliseconds: 300), never),
      contains('min cap'),
    );
    await child.exitCode;
    expect(
      await waitForProcess(child.pid, Duration.zero, never),
      contains('exited'),
    );
  });
}
