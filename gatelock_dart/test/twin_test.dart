@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  test('signatures and the evening lockdown are those of Python', () async {
    final twin = await Twin.start();
    Future<Object?> python(Map<String, Object?> ask) =>
        twin.call(ask['call']! as String, ask);
    final dir = tempFolder();
    final file = File('${dir.path}/file');
    final random = Random(656);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];

    final integrity = LogIntegrity(keyFile: file, warn: ignore);
    for (var i = 0; i < 300; i++) {
      if (i % 20 == 19) {
        file.deleteSync();
      } else {
        file.writeAsBytesSync([
          for (var n = random.nextInt(8); n > 0; n--)
            pick([0, 9, 10, 11, 12, 13, 28, 32, 65, 133, 160, 255]),
        ]);
      }
      final entry = <String, Object?>{
        for (var n = random.nextInt(5); n > 0; n--)
          pick(['date', 'ż', '😀', 'a"b', '']): pick<Object?>([
            1, 0.1, 1e22, true, null, 'zażółć\n', [1, 'x'], {'b': 1, 'a': 2}, //
          ]),
      };
      final signed = integrity.sign(entry);
      expect(
        signed,
        await python({'call': 'sign', 'path': file.path, 'entry': entry}),
      );
      entry['hmac'] = pick([signed, signed, 'x', '', 5, null]);
      expect(
        integrity.verify(entry),
        await python({'call': 'verify', 'path': file.path, 'entry': entry}),
        reason: '$entry',
      );
      if (!file.existsSync()) file.createSync();
    }

    var evenings = 0;
    for (var i = 0; i < 600; i++) {
      final now = 1767000000 + random.nextInt(31536000);
      final near = now - random.nextInt(30000) + 1500;
      file.writeAsStringSync(
        random.nextInt(5) > 0
            ? '$near\n'
            : pick([
                '',
                'x',
                ' $near ',
                '+$near',
                '-5',
                '1_0',
                '1__0',
                '$near.0',
                'ż',
                '9' * 30,
                '9' * 13,
              ]),
      );
      final locked = eveningLockdownToday(
        stamp: file,
        now: DateTime.fromMillisecondsSinceEpoch(now * 1000),
        warn: ignore,
      );
      if (locked != null) evenings++;
      expect(
        locked == null ? null : locked.millisecondsSinceEpoch ~/ 1000,
        await python({'call': 'night', 'path': file.path, 'now': now}),
        reason: '$now ${file.readAsStringSync()}',
      );
    }
    expect(evenings, greaterThan(60));
  });

  test('the morning skip is that of Python', () async {
    final twin = await Twin.start();
    final dir = tempFolder();
    final file = File('${dir.path}/morning.json');
    final key = File('${dir.path}/key')..writeAsStringSync('secret');
    final signer = LogIntegrity(keyFile: key, warn: ignore);
    final random = Random(657);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    var skips = 0;
    for (var i = 0; i < 600; i++) {
      final now = DateTime(2026, 9, 19, 9, random.nextInt(60));
      final entry = <String, Object?>{
        'date': pick(['2026-09-19', '2026-09-19', '2026-09-18', 5]),
        'outcome': pick(['completed', 'live', null, 3]),
        'exempt_until': pick([
          '2026-09-19T11:00:00+02:00',
          '2026-09-19T11:00:00.5+02:00',
          '2026-09-19T12:00:00Z',
          '2026-09-19T09:30:00+02:00',
          '2026-09-19T11:00:00',
          'later',
          null,
        ]),
      };
      if (random.nextInt(8) > 0) entry['hmac'] = signer.sign(entry);
      if (random.nextInt(8) == 0) entry['extra'] = 1;
      file.writeAsStringSync(
        random.nextInt(9) > 0 ? jsonEncode(entry) : pick(['', '[1]', '{']),
      );
      final skip = await morningSkip(
        wait: false,
        file: file,
        integrity: signer,
        clock: () => now,
        warn: ignore,
      );
      if (skip != null) skips++;
      expect(
        skip == null ? null : [skip.outcome, secondsOf(skip.exemptUntil)],
        await twin.call('morning', {
          'path': file.path,
          'key': key.path,
          'now': secondsOf(now),
        }),
        reason: file.readAsStringSync(),
      );
    }
    expect(skips, greaterThan(60));
  });

  test('a claim reads and writes as in Python', () async {
    final twin = await Twin.start();
    final random = Random(658);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    var good = 0;
    for (var i = 0; i < 1000; i++) {
      Object? odd(Object? usual) => random.nextInt(12) > 0
          ? usual
          : pick<Object?>([
              null, true, false, 0, 1.9, -2.5, '', '7', ' 8 ', '1_0', 'x', //
              '+3', '-0', '1.5', 'ż😀',
            ]);
      final raw = {
        'app': odd('diet_guard'),
        'rank': odd(100),
        'pid': odd(4242),
        'started': odd('2026-09-19T09:00:00+00:00'),
        'grab': odd(pick(['none', 'local', 'global'])),
        'disable_vt': odd(random.nextBool()),
        'instance_id': odd('abc'),
        if (random.nextInt(4) > 0) 'grab_held': odd(random.nextBool()),
        if (random.nextInt(4) == 0) 'released': odd('def'),
      };
      if (random.nextInt(20) == 0) raw.remove(pick([...raw.keys]));
      final text = random.nextInt(30) == 0
          ? pick(['', '[]', '3', '{', 'null'])
          : '${jsonEncode(raw)}${' ' * random.nextInt(3)}';
      final claim = Claim.fromJson(text);
      if (claim != null) good++;
      expect(
        claim?.toJson(),
        await twin.call('parse', {'text': text}),
        reason: text,
      );
    }
    expect(good, inInclusiveRange(500, 950));
  });

  test('lockers of both twins see each other', () async {
    final twin = await Twin.start();
    final random = Random(659);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final dir = tempFolder();
    final ours = <Arbiter>[];
    final theirs = <String>[];
    final reasons = <String>{};
    final watcher = Arbiter(
      'watcher',
      1,
      grab: 'none',
      disableVt: false,
      runtimeDir: dir, //
      warn: ignore,
    )..publish();
    final pyWatcher = await twin.call('make', {
      'app': 'py', 'rank': 2, 'grab': 'none', 'vt': false, //
      'path': dir.path,
    }) as String?;
    for (var i = 0; i < 500; i++) {
      final arbiter = ours.isEmpty ? null : pick(ours);
      final id = theirs.isEmpty ? null : pick(theirs);
      switch (random.nextInt(9)) {
        case 0 when ours.length < 4:
          ours.add(
            Arbiter(
              'dart$i',
              pick([100, 150, 200, 300]), //
              grab: pick(['none', 'local', 'global']),
              disableVt: random.nextBool(),
              runtimeDir: dir,
              warn: ignore, //
            )..publish(),
          );
        case 1 when theirs.length < 4:
          final made = await twin.call('make', {
            'app': 'py$i', 'rank': pick([100, 150, 200, 300]), //
            'grab': pick(['none', 'local', 'global']),
            'vt': random.nextBool(), 'path': dir.path, //
          });
          theirs.add(made! as String);
        case 2 when arbiter != null:
          final before = arbiter.describeHolder();
          expect(
            arbiter.acquireHolder(),
            before == null || arbiter.holdsScreen,
          );
        case 3 when id != null:
          final before = watcher.describeHolder();
          expect(
            await twin.call('acquire', {'id': id}),
            before == null || before.instanceId == id,
          );
        case 4 when arbiter != null:
          arbiter.setGrabHeld(held: random.nextBool());
        case 5 when id != null:
          await twin.call('grab', {'id': id, 'held': random.nextBool()});
        case 6 when arbiter != null:
          if (random.nextBool()) {
            arbiter.dropHolder();
          } else {
            arbiter.release();
            ours.remove(arbiter);
          }
        case 7 when id != null:
          if (random.nextBool()) {
            await twin.call('drop', {'id': id});
          } else {
            await twin.call('release', {'id': id});
            theirs.remove(id);
          }
        default:
          // A claim whose owner has died.
          File('${dir.path}/claims/0999-1-dead$i.json').writeAsStringSync('{}');
      }
      expect([
        for (final claim in watcher.live()) claim.toJson(),
      ], await twin.call('live', {'id': pyWatcher}));
      expect(watcher.live().length, ours.length + theirs.length + 2);
      expect([
        for (final c in heldGrabs(Directory('${dir.path}/claims')))
          c.instanceId,
      ], await twin.call('held', {'path': dir.path}));
      expect(
        watcher.describeHolder()?.toJson(),
        await twin.call('holder', {'id': pyWatcher}),
      );
      // The verdict of Python's watcher and of ours meet the same claims.
      final mine = watcher.evaluate();
      final other = (await twin.call('verdict', {'id': pyWatcher}))! as List;
      reasons.add(mine.reason.name);
      final higher = watcher
          .live()
          .where((claim) => claim.rank > 2)
          .firstOrNull;
      expect(other[1], higher?.instanceId);
      if (higher != null) expect(mine.blockedBy?.instanceId, higher.instanceId);
    }
    expect(reasons, contains('outranked'));

    // A crash of Python leaves files; the next look finds nobody.
    await twin.kill();
    expect(watcher.live().length, ours.length + 1);
    for (final arbiter in [...ours, watcher]) {
      arbiter.release();
    }
    expect(Directory('${dir.path}/claims').listSync(), isEmpty);
  });

  test('an agent release counts when it does in Python', () async {
    final twin = await Twin.start();
    final random = Random(660);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final dir = tempFolder();
    var honouredOnes = 0;
    for (var i = 0; i < 400; i++) {
      final proc = Directory('${dir.path}/$i')..createSync();
      if (random.nextInt(20) > 0) {
        File('${proc.path}/stat').writeAsStringSync('cpu 1\nbtime 1000000\n');
      }
      final depth = 1 + random.nextInt(4);
      final claude = random.nextInt(8) == 0 ? 99 : 1 + random.nextInt(depth);
      for (var n = 0; n <= depth; n++) {
        if (random.nextInt(25) == 0) continue;
        final own = Directory('${proc.path}/${10 + n}')..createSync();
        final start = random.nextInt(10) == 0 ? 100 : 60000 + n;
        File('${own.path}/stat').writeAsStringSync(
          '${10 + n} (a ) b) S ${n == depth ? 1 : 11 + n} '
          '${List.filled(17, 0).join(' ')} $start 0 0\n',
        );
        Link('${own.path}/exe').createSync(
          n == claude
              ? pick(['/c/versions/2.1', '/c/versions/2.0 (deleted)'])
              : pick(['/usr/bin/python3', '/c/versions/x/y', '/c/versions']),
        );
      }
      final claims = [
        Claim(
          app: 'agent_release',
          rank: 9000,
          pid: 10,
          started: 'x', //
          grab: 'global',
          disableVt: true,
          instanceId: 'r$i', //
          released: pick(['lock', 'lock', 'lock', 'lock', 'gone', '']),
        ),
        Claim(
          app: pick(['diet', 'diet', 'diet', 'diet', 'agent_release']),
          rank: 100,
          pid: 5, //
          started: random.nextInt(9) == 0
              ? 'bad'
              : '1970-01-12T13:55:${pick(['00', '30'])}+00:00',
          grab: pick(['global', 'global', 'global', 'none']), //
          disableVt: true,
          instanceId: 'lock',
        ),
      ];
      final now = pick([1000700.0, 1001790.0, 1001800.5, 1001900.0]);
      final kept = [
        for (final claim in honoured(
          claims,
          procs: ProcTable(
            root: proc.path,
            claudeDir: '/c/versions',
            ticks: 100,
          ),
          now: now,
          warn: ignore,
        ))
          claim.instanceId,
      ];
      if (kept.contains('r$i')) honouredOnes++;
      expect(
        kept,
        await twin.call('proof', {
          'claims': [for (final claim in claims) claim.toJson()],
          'root': proc.path, 'claude': '/c/versions', 'now': now, //
        }),
        reason: '$i',
      );
    }
    expect(honouredOnes, inInclusiveRange(20, 300));
  });
}
