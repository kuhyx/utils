import 'package:freedays/freedays.dart';
import 'package:test/test.dart';

import 'support.dart';

const today = Day(2026, 10, 20);

void main() {
  test(
    'a day is free from the mark to the release, and only that day',
    () async {
      final days = Home().days;
      expect(await days.isFreeDay(), isFalse);
      expect(await days.lookup(), isNull);
      final entry = await days.mark(today, reason: 'rest');
      expect(
        (entry.isFree, entry.consumed, entry.reason),
        (true, true, 'rest'),
      );
      expect(await days.isFreeDay(), isTrue);
      expect(await days.isFreeDay(today + 1), isFalse);
      expect(await days.isFreeDay(today + -1), isFalse);
      await days.release(today);
      expect(await days.isFreeDay(), isFalse);
      expect((await days.lookup())!.reason, isEmpty);
    },
  );

  test('a day that came stays spent, a day ahead is refunded', () async {
    final home = Home();
    final days = home.days;
    await days.mark(today);
    await days.mark(today + 1);
    await days.mark(today + 2);
    expect((await days.status()).left, 32);
    expect((await days.release(today)).consumed, isTrue);
    expect((await days.release(today + 2)).consumed, isFalse);
    expect((await days.status()).left, 33);
    home.now = home.now.add(const Duration(days: 1));
    expect((await days.release(today + 1)).consumed, isTrue);
    expect((await days.status()).left, 33);
    // Marked again on a clock that is behind: it was spent, so it stays spent.
    home.now = home.now.subtract(const Duration(days: 1));
    expect((await days.mark(today + 1)).consumed, isTrue);
  });

  test('each refusal has its own type and writes nothing', () async {
    final home = Home();
    final days = home.days;
    await days.mark(today + 1);
    final before = home.poolFile.readAsStringSync();
    await expectLater(days.mark(today + -1), throwsA(isA<PastDateException>()));
    await expectLater(
      days.mark(today + 1),
      throwsA(isA<AlreadyFreeException>()),
    );
    await expectLater(days.release(today), throwsA(isA<NotFreeException>()));
    final small = FreeDays(
      directory: days.pool.directory,
      clock: () => home.now,
      budget: 1,
      isSickDay: (day) async => day == today + 5,
    );
    await expectLater(
      small.mark(today + 2),
      throwsA(isA<BudgetExhaustedException>()),
    );
    await expectLater(
      small.mark(today + 5),
      throwsA(isA<SickDayConflictException>()),
    );
    expect(home.poolFile.readAsStringSync(), before);
    // The budget is of the year of the day, not of today.
    await small.mark(const Day(2027, 1, 2));
    expect((await small.status()).left, 0);
    expect((await small.status(year: 2027)).left, 0);
    expect((await small.status(year: 2028)).left, 1);
  });

  test('the change of a slow clock still wins over its own past', () async {
    final home = Home();
    await home.days.mark(today + 3);
    home.now = home.now.subtract(const Duration(hours: 5));
    await home.days.release(today + 3);
    expect(await home.days.isFreeDay(today + 3), isFalse);
  });

  test('a day that is today at the wall clock counts, not in UTC', () async {
    final home = Home()..now = DateTime(2026, 10, 20, 0, 5);
    await home.days.mark(today);
    expect(await home.days.isFreeDay(), isTrue);
    home.now = DateTime(2026, 10, 20, 23, 59);
    expect(await home.days.isFreeDay(), isTrue);
    home.now = DateTime(2026, 10, 21);
    expect(await home.days.isFreeDay(), isFalse);
  });

  test('Tuesday, Wednesday and Thursday are workdays', () {
    expect(
      [for (var i = 0; i < 7; i++) isWorkday(const Day(2026, 10, 19) + i)],
      [false, true, true, true, false, false, false],
    );
  });

  test('the command answers scripts with its exit code', () async {
    final home = Home();
    expect(await home.run(['check']), (
      1,
      '2026-10-20: normal rules apply\n',
      '',
    ));
    expect(await home.run(['mark', 'tomorrow', '--reason', 'x']), (
      0,
      '2026-10-21 is now a free day (34 left in 2026)\n',
      '',
    ));
    expect((await home.run(['check', '2026-10-21'])).$1, 0);
    expect(await home.run(['mark', '2026-10-19']), (
      1,
      '',
      'error: 2026-10-19 has already passed -- free days are declared, '
          'not backdated\n',
    ));
    expect((await home.run(['mark', 'soon'])).$1, 2);
    for (final wrong in <List<String>>[
      [],
      ['fly'],
      ['mark'],
      ['check', 'today', 'today'],
      ['status', '--year', 'x'],
      ['status', '--fast'],
    ]) {
      final (code, out, err) = await home.run(wrong);
      expect((code, out), (2, ''), reason: '$wrong');
      expect(err, contains('error: '), reason: '$wrong');
    }
    final (code, help, _) = await home.run(['--help']);
    expect(code, 0);
    expect(help, contains('sync-quiet'));
  });
}
