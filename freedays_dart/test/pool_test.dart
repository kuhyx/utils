@TestOn('linux')
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:freedays/freedays.dart';
import 'package:test/test.dart';

import 'support.dart';

const today = Day(2026, 10, 20);

void main() {
  test('a broken pool frees no day, and no command writes over it', () async {
    for (final text in ['', 'broken', '[]', '{"2026-10-20": 1}', 'null']) {
      final home = Home()..writePool(text);
      expect(await home.days.isFreeDay(), isFalse, reason: text);
      expect(home.warnings, hasLength(1), reason: text);
      await expectLater(
        home.days.mark(today),
        throwsA(isA<UnreadablePoolException>()),
      );
      final (code, _, err) = await home.run(['release', 'today']);
      expect(code, 1);
      expect(err, startsWith('error: the free-day pool '));
      expect('\n'.allMatches(err), hasLength(1));
      expect(home.poolFile.readAsStringSync(), text);
    }
  });

  test(
    'bytes that are not text and a folder in its place are the same',
    () async {
      final home = Home()..writePool('');
      home.poolFile.writeAsBytesSync([0xff, 0xfe, 0]);
      expect(await home.days.isFreeDay(), isFalse);
      home.poolFile.deleteSync();
      Directory(home.poolFile.path).createSync();
      expect(await home.days.isFreeDay(), isFalse);
      expect(home.warnings, hasLength(2));
    },
  );

  test('a missing pool is empty, and that is no warning', () async {
    final home = Home();
    expect(await home.days.isFreeDay(), isFalse);
    expect(home.warnings, isEmpty);
  });

  test('a deleted or foreign record frees no day', () async {
    const clock = Hlc(wallTimeMs: 5, counter: 0, nodeId: 'phone');
    final home = Home()
      ..writePool(
        logToJson({
          '$today': Record(
            id: '$today',
            deleted: true,
            fields: const {'state': ('free', clock)},
          ),
          '${today + 1}': Record(
            id: '${today + 1}',
            fields: const {'state': (1, clock)},
          ),
        }),
      );
    expect(await home.days.isFreeDay(), isFalse);
    expect(await home.days.isFreeDay(today + 1), isFalse);
  });

  test('the trail is signed, and shows a line that was edited', () async {
    final home = Home();
    await home.days.mark(today, reason: 'ż');
    await home.days.release(today);
    final [mark, release] = home.trail;
    expect((mark['action'], release['action']), ('mark', 'release'));
    expect(await home.days.pool.isGenuine(mark), isTrue);
    expect(
      await home.days.pool.isGenuine({...mark, 'day': '2026-10-21'}),
      isFalse,
    );
    final key = home.days.pool.file('hmac.key');
    expect(key.statSync().modeString(), 'rw-------');
    key.writeAsStringSync('other');
    expect(await home.days.pool.isGenuine(mark), isFalse);
  });

  test('without a key or a trail the day is still marked', () async {
    final home = Home();
    Directory(home.days.pool.file('hmac.key').path).createSync(recursive: true);
    await home.days.mark(today);
    expect(home.trail.single['hmac'], isNull);
    expect(home.warnings, hasLength(1));

    final other = Home();
    Directory(
      other.days.pool.file('audit.jsonl').path,
    ).createSync(recursive: true);
    await other.days.mark(today);
    expect(await other.days.isFreeDay(), isTrue);
    expect(other.warnings, hasLength(1));
  });

  test('a day is read as a person types it', () {
    expect(resolveDay(' Today ', today), today);
    expect(
      resolveDay('TOMORROW', const Day(2026, 12, 31)),
      const Day(2027, 1, 1),
    );
    expect(resolveDay('2026-11-02', today), const Day(2026, 11, 2));
    for (final junk in ['', 'yesterday', '2026-02-30', '2.11.2026']) {
      expect(() => resolveDay(junk, today), throwsFormatException);
    }
  });
}
