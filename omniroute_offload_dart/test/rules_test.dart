/// What must hold without the Python twin, and where the port differs from it
/// on purpose.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniroute_offload/omniroute_offload.dart';
import 'package:python_compat/lock.dart';
import 'package:test/test.dart';

import 'support.dart';

const String _state = 'home/.local/state/omniroute-gateway/omni-test';
const String _backups = 'home/data/backups/omniroute/omni-test';
const String _ranking = 'model\ttools\ttetris\tmax_prompt\n';

void main() {
  late Directory temp;
  late World world;
  late StringBuffer log;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('omniroute_rules');
    world = await World.start(Directory('${temp.path}/world'));
  });
  setUp(() {
    world.reset();
    log = StringBuffer();
  });
  tearDownAll(() async {
    await world.stop();
    temp.deleteSync(recursive: true);
  });

  Future<int> gateway(String command) =>
      runGateway([command], gateway: world.gateway(log), out: log);

  Future<int> ask(
    List<String> arguments, {
    List<int>? piped,
    StringSink? out,
  }) => runAsk(
    arguments,
    piped: piped == null ? null : Stream.value(piped),
    environment: world.environment,
    privacy: world.privacy,
    server: world.url,
    out: out ?? log,
    err: log,
  );

  group('free-llm', () {
    test('sends nothing like a credential, also with --force', () async {
      world.write('scratch/a.txt', 'AKIA${'A' * 16}');
      for (final arguments in [
        ['--force', '-f', world.file('scratch/a.txt').path, 'what?'],
        ['--force', 'is sk-${'a' * 24} a key?'],
      ]) {
        expect(await ask(arguments), 2);
      }
      expect(world.requests, isEmpty);
      expect('$log', contains('looks like a credential (AKIAAAAA...)'));
    });

    test('exits with 3 where Python crashes', () async {
      for (final body in <Object?>[
        '{broken',
        <Object?>[],
        {'choices': <Object?>[]},
        {'choices': 3},
      ]) {
        world.models = {comboName: (status: 200, body: body)};
        expect(await ask(['what?']), 3, reason: '$body');
      }
      world.write('dead', '');
      expect(await ask(['what?']), 3);
      world.file('home/.config/omniroute/api_key').deleteSync();
      expect(await ask(['what?']), 3);
      expect('free-llm failed: '.allMatches('$log'), hasLength(6));
    });

    test('reads a pipe that is not UTF-8', () async {
      expect(await ask(['what?'], piped: [0x61, 0xff, 0x0a]), 0);
      expect(world.requests.single, contains(r'a\ufffd\n'));
    });

    test('shows its help', () async {
      expect(await ask(['--help']), 0);
      expect('$log', contains('--max-tokens'));
    });
  });

  group('privacy', () {
    test('a broken memory of GitHub is asked anew', () async {
      for (final arguments in [
        ['init', '-q', world.file('repo').path],
        [
          ...['-C', world.file('repo').path, 'remote', 'add', 'origin'],
          'git@github.com:a/b.git',
        ],
      ]) {
        expect(Process.runSync('git', arguments).exitCode, 0);
      }
      world
        ..write('gh_a_b', 'PUBLIC')
        ..write(
          'home/.cache/omniroute_offload/visibility.json',
          '{"a/b": ["PUBLIC"], "c/d": {"visibility": "PUBLIC", "at": 1}}',
        );
      expect(await world.privacy.fileRefusal(world.file('repo').path), isNull);
      expect(await world.privacy.fileRefusal(world.file('repo').path), isNull);
      expect(world.file('gh.log').readAsLinesSync(), hasLength(1));
      final kept = jsonDecode(
        world
            .file('home/.cache/omniroute_offload/visibility.json')
            .readAsStringSync(),
      );
      expect(kept, containsPair('c/d', containsPair('at', 1)));
    });

    test('a repo that git does not open is not for all', () async {
      final git = Link(world.file('bin/git').path)..deleteSync();
      addTearDown(() {
        File(git.path).deleteSync();
        git.createSync('/usr/bin/git');
      });
      world
        ..write('scratch/repo/a.txt', 'a')
        ..write(
          'bin/git',
          '#!/bin/bash\necho "dubious ownership" >&2\nexit 128\n',
        );
      Process.runSync('chmod', ['+x', git.path]);
      final path = world.file('scratch/repo/a.txt').path;
      expect(
        await world.privacy.fileRefusal(path),
        contains('dubious ownership'),
      );
    });

    test('the hook is silent whatever comes in', () async {
      for (final text in ['', '{', 'null', '{"tool_name": "Read"}']) {
        final input = Stream.value(utf8.encode(text));
        expect(await runReadHook(input, out: log), 0);
      }
      expect(await runReadHook(Stream.value([0xff]), out: log), 0);
      expect('$log', isEmpty);
    });
  });

  group('the gateway', () {
    test('skips a row of the ranking that it cannot read', () async {
      world.write(
        'home/.config/omniroute/order.tsv',
        '${_ranking}bad/a\tyes\tmany\t64000\nbad/b\tyes\n'
            'kilo/a\tyes\t0.9\t64000\n',
      );
      expect(await gateway('combo'), 0);
      expect('$log', 'free-best: kilo/a\n');
      expect(world.requests.last, contains('"models": ["kilo/a"]'));
    });

    test('keeps no half backup', () async {
      world.write('fail_cp', '');
      expect(await gateway('backup'), 1);
      expect(world.file(_backups).existsSync(), isFalse);
      expect(Directory(world.file(_backups).path).listSync(), isEmpty);
      expect(world.file('status').readAsStringSync(), 'running\n');
      expect('$log', contains('docker cp failed: no cp today'));
    });

    test('a popup without an id is followed by a new one', () async {
      world
        ..write('$_state/notify_id', '')
        ..write('$_state/alert.json', '{"down_since": "then"}');
      expect(await gateway('health'), 0);
      expect(
        world.file('notify.log').readAsStringSync(),
        contains('--replace-id=0 '),
      );
      expect(world.file('$_state/notify_id').readAsStringSync(), '7');
    });

    test('an update waits for a check, a check skips', () async {
      world
        ..write('$_state/image', 'diegosouzapw/omniroute:4.0.0-web\n')
        ..tags = [
          {'name': '3.9.0-web'},
        ];
      final lock = FileLock.tryOf(world.file('$_state/lock').path)!;
      expect(await gateway('health'), 0);
      expect('$log', 'update in progress: health skipped\n');
      var done = false;
      final update = gateway('update').whenComplete(() => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(done, isFalse);
      expect(world.requests, isEmpty);
      lock.release();
      expect(await update, 0);
      expect('$log', contains('up to date: '));
    });

    test('a docker that is not there is told, not a crash', () async {
      final docker = world.file('bin/docker');
      final away = docker.renameSync(world.file('bin/away').path);
      addTearDown(() => away.renameSync(docker.path));
      world.write('dead', '');
      expect(await gateway('health'), 1);
      expect('$log', contains('fix ladder failed'));
      expect(
        jsonDecode(world.file('$_state/alert.json').readAsStringSync()),
        contains('down_since'),
      );
    });

    test('says how to use it', () async {
      expect(await gateway('nope'), 2);
      expect(await gateway('--help'), 0);
      expect('usage: '.allMatches('$log'), hasLength(2));
    });
  });

  test('a remote of GitHub has a name', () {
    expect(githubSlug('git@github.com:a/b.c.git\n'), 'a/b.c');
    expect(githubSlug('https://github.com/a/b/'), 'a/b');
    expect(githubSlug('https://example.com/a/b'), isNull);
  });
}
