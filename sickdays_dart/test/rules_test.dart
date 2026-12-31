import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:sickdays/sickdays.dart';
import 'package:test/test.dart';

import 'support.dart';

const today = Day(2026, 10, 20);
const List<Locker> all = Locker.values;

void main() {
  test('a sick day stands all down but what it keeps, that day only', () async {
    final days = Home().days;
    Future<List<Locker>> down([Day? day]) async => [
      for (final locker in all)
        if (await days.standsDown(locker, day)) locker,
    ];
    expect(await down(), isEmpty);
    await days.add(today, keep: {Locker.leetcode, Locker.book});
    await days.add(today + 1);
    expect(await down(), [
      Locker.workout,
      Locker.diet,
      Locker.alarm,
      Locker.focus,
    ]);
    expect(await days.keptLockers(), {Locker.leetcode, Locker.book});
    expect(await down(today + 1), all);
    expect(await down(today + 2), isEmpty);
    await days.setKept(today, {});
    expect(await down(), all);
    await days.remove(today);
    expect(await down(), isEmpty);
  });

  test('each refusal has its own type and writes nothing', () async {
    final home = Home();
    final days = home.days;
    await days.add(today + 1);
    final before = home.poolFile.readAsStringSync();
    final past = throwsA(isA<PastDateException>());
    final normal = throwsA(isA<NotSickException>());
    await expectLater(days.add(today + -1), past);
    await expectLater(days.remove(today + -1), past);
    await expectLater(days.setKept(today + -1, {}), past);
    await expectLater(
      days.add(today + 1),
      throwsA(isA<AlreadySickException>()),
    );
    await expectLater(days.remove(today), normal);
    await expectLater(days.setKept(today, {}), normal);
    final booked = SickDays(
      directory: days.pool.directory,
      clock: () => home.now,
      isFreeDay: (_) async => true,
    );
    await expectLater(
      booked.add(today),
      throwsA(isA<FreeDayConflictException>()),
    );
    final blind = SickDays(
      directory: days.pool.directory,
      clock: () => home.now,
      isFreeDay: (_) => throw ConflictCheckUnavailableException('no pool'),
    );
    await expectLater(
      blind.add(today),
      throwsA(isA<ConflictCheckUnavailableException>()),
    );
    expect(home.poolFile.readAsStringSync(), before);
  });

  test('a broken pool switches no lock off, and stays as it is', () async {
    for (final text in ['', 'broken', '[]', '{"2026-10-20": 1}']) {
      final home = Home()..writePool(text);
      for (final locker in all) {
        expect(await home.days.standsDown(locker), isFalse, reason: text);
      }
      final broken = throwsA(isA<UnreadablePoolException>());
      await expectLater(home.days.add(today), broken);
      await expectLater(home.days.remove(today), broken);
      await expectLater(home.days.setKept(today, {}), broken);
      await expectLater(home.days.importLegacy([today]), broken);
      expect(home.poolFile.readAsStringSync(), text);
      expect(home.warnings, isNotEmpty);
    }
  });

  group('the keep of a record', () {
    Hlc at(int time) => Hlc(wallTimeMs: time, counter: 0, nodeId: 'phone');
    Future<Set<Locker>> kept(Object? value, {int time = 5}) async {
      final home = Home()
        ..writePool(
          logToJson({
            '$today': Record(
              id: '$today',
              fields: {'state': ('sick', at(5)), 'keep': (value, at(time))},
            ),
          }),
        );
      final found = await home.days.keptLockers();
      for (final locker in all) {
        expect(await home.days.standsDown(locker), !found.contains(locker));
      }
      return found;
    }

    test('counts from the tick of the state on, not before', () async {
      expect(await kept(['book']), {Locker.book});
      expect(await kept(['book'], time: 6), {Locker.book});
      expect(await kept(['book'], time: 4), isEmpty);
      expect(await kept('junk', time: 4), isEmpty);
    });

    test('keeps every locker when it is malformed', () async {
      for (final junk in [
        'book',
        null,
        1,
        <String, Object?>{},
        [1, 'book'],
      ]) {
        expect(await kept(junk), all.toSet(), reason: '$junk');
      }
    });

    test('skips the lockers of a later version', () async {
      expect(await kept(['book', 'garden']), {Locker.book});
    });
  });

  test('a changed keep does not undo a removal on another device', () async {
    final remote = MemoryRemote();
    final (pc, phone) = (Home(), Home());
    await pc.days.add(today);
    await pc.days.pool.sync(client: remote);
    await phone.days.pool.sync(client: remote);
    pc.now = pc.now.add(const Duration(minutes: 1));
    phone.now = phone.now.add(const Duration(minutes: 2));
    await pc.days.remove(today);
    await phone.days.setKept(today, {Locker.diet});
    for (final home in [phone, pc, phone]) {
      await home.days.pool.sync(client: remote);
    }
    expect(await pc.days.isSickDay(), isFalse);
    expect(await phone.days.isSickDay(), isFalse);
    expect(
      remote.files.keys,
      contains(matches(r'^sickdays-sync/devices/[0-9a-f-]+/sick_days\.json$')),
    );
    // An old keep does not come back with the day.
    pc.now = pc.now.add(const Duration(minutes: 9));
    await pc.days.add(today);
    expect(await pc.days.keptLockers(), isEmpty);
  });

  test('a changed keep beats a state from a clock that runs ahead', () async {
    final ahead = Home()..now = DateTime(2026, 10, 20, 20);
    await ahead.days.add(today);
    final home = Home()..writePool(ahead.poolFile.readAsStringSync());
    await home.days.setKept(today, {Locker.alarm});
    expect(await home.days.keptLockers(), {Locker.alarm});
    await home.days.remove(today);
    expect(await home.days.isSickDay(), isFalse);
  });

  test('old days are imported once, and each change is signed', () async {
    final home = Home();
    final old = [const Day(2026, 7, 24), const Day(2026, 6, 21)];
    expect(await home.days.importLegacy([...old, old.first]), old.reversed);
    expect(await home.days.importLegacy(old), isEmpty);
    await home.days.add(today, keep: {Locker.focus, Locker.book});
    await home.days.setKept(today, {});
    await home.days.remove(today);
    expect(
      [for (final line in home.trail) (line['action'], '${line['keep']}')],
      [
        ('import', 'null'),
        ('import', 'null'),
        ('add', '[book, focus]'),
        ('keep', '[]'),
        ('remove', 'null'),
      ],
    );
    expect(home.trail.first.containsKey('keep'), isFalse);
    for (final line in home.trail) {
      expect(await home.days.pool.isGenuine(line), isTrue);
    }
  });

  test('the command answers scripts with its exit code', () async {
    final home = Home();
    Future<void> gives(String line, int code, String out) async =>
        expect(await home.run(line.split(' ')), (code, out, ''), reason: line);
    await gives('list', 0, 'no sick days\n');
    await gives(
      'add --keep=diet --keep alarm',
      0,
      '2026-10-20 is now a sick day  keep: alarm, diet\n',
    );
    await gives('check --locker diet', 1, '2026-10-20: diet applies\n');
    await gives('check --locker book', 0, '2026-10-20: book stands down\n');
    await gives('check tomorrow', 1, '2026-10-21: normal day\n');
    await gives('list', 0, '2026-10-20  (today)  keep: alarm, diet\n');
    await gives('keep today', 0, '2026-10-20: every locker stands down\n');
    for (final wrong in [
      'add --keep=garden',
      'keep',
      'keep today garden',
      'check --locker garden',
      'add soon',
      'list all',
    ]) {
      expect((await home.run(wrong.split(' '))).$1, 2, reason: wrong);
    }
    expect((await home.run(['add'])).$1, 1);
    expect((await home.run(['gui'], openWindow: () async => 7)).$1, 7);
    expect(
      (await home.run([
        'gui',
      ], openWindow: () => throw const FileSystemException('no window'))).$1,
      1,
    );
  });

  test('without its own reader it asks the real pool of free days', () async {
    // In a home of its own: a broken pool of free days must refuse the day.
    final home = Directory.systemTemp.createTempSync('sickdays_home');
    addTearDown(() => home.deleteSync(recursive: true));
    final free = File('${home.path}/.local/share/freedays/free_days.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('broken');
    Future<ProcessResult> add() => Process.run(
      Platform.resolvedExecutable,
      ['bin/sickdays.dart', 'add'],
      environment: {'HOME': home.path},
    );
    final refused = await add();
    expect(refused.exitCode, 1);
    expect(refused.stderr, contains('cannot check the free-day pool'));
    free.deleteSync();
    final added = await add();
    expect(added.exitCode, 0, reason: '${added.stderr}');
    expect(
      File('${home.path}/.local/share/sickdays/sick_days.json').existsSync(),
      isTrue,
    );
  });
}
