/// What the library reads from outside: switch files, the CS2 lock, projects.
@TestOn('linux')
library;

import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('a switch file', () {
    test('that is missing is parked', () {
      final library = Home().library();
      expect(library.leisureFrom(), leisureParked);
      expect(library.sevenFrom(), Day.max);
    });

    test('moves the day, also when it appears while running', () {
      final home = Home();
      final library = home.library();
      const day = Day(2026, 11, 3);
      expect(library.leisureActive(day), isFalse);
      home.file('leisure_from').writeAsStringSync('$day\n');
      expect(library.leisureActive(day), isTrue);
      expect(library.leisureActive(day - 1), isFalse);
      expect(library.gamingBaseMinutesFor(day), leisureBaseMinutes);
      expect(library.gamingCeilingMinutesFor(day), leisureCeilingMinutes);
      expect(library.leisureActive(gamingUnlimitedFrom), isFalse);
    });

    test('with any other text is parked', () {
      final home = Home();
      for (final text in [
        '',
        '20261103',
        '2026-11-03\n\n',
        ' 2026-11-03',
        '2026-13-03',
        '2026-11-03 # why',
        '٢٠٢٦-11-03',
        '2026-11-03\n'.padRight(65, 'x'),
      ]) {
        home.file('leisure_from').writeAsStringSync(text);
        expect(home.library().leisureFrom(), leisureParked, reason: text);
      }
    });

    test('that is no plain file is parked and never blocks', () {
      final home = Home();
      home.file('real').writeAsStringSync('2026-11-03\n');
      final path = home.file('leisure_from').path;
      void parked() => expect(home.library().leisureFrom(), leisureParked);

      Link(path).createSync(home.file('real').path);
      parked();
      Link(path).deleteSync();
      Directory(path).createSync();
      parked();
      Directory(path).deleteSync();
      expect(Process.runSync('mkfifo', [path]).exitCode, 0);
      parked();
    });

    test('for 07:00 moves the ceiling, but no day before the rule', () {
      final home = Home();
      final library = home.library();
      expect(library.shutdownCeilingFor(earlyFrom - 1), 23 * 60);
      expect(library.shutdownCeilingFor(earlyFrom), 22 * 60 + 30);
      home.file('seven_from').writeAsStringSync('2026-11-01');
      expect(library.shutdownCeilingFor(earlyFrom - 1), 23 * 60);
      expect(library.shutdownCeilingFor(earlyFrom), 22 * 60);
    });
  });

  group('the CS2 lock', () {
    const day = Day(2026, 12, 16);

    test('is parsed strictly', () {
      LockDay? parse(String row) => parseLockDay('[$row]', day);
      final good = parse('3, {"day": "2026-12-16", "asks": 40, "owed": 15}')!;
      expect((good.asks, good.owed), (40, 15));
      for (final bad in [
        '{"day": "2026-12-17", "asks": 40, "owed": 15}',
        '{"day": "2026-12-16", "asks": 40}',
        '{"day": "2026-12-16", "asks": true, "owed": 0}',
        '{"day": "2026-12-16", "asks": 40, "owed": -1}',
        '{"day": "2026-12-16", "asks": 40.0, "owed": 0}',
      ]) {
        expect(parse(bad), isNull, reason: bad);
      }
      expect(parseLockDay('{}', day), isNull);
      expect(parseLockDay('oops', day), isNull);
    });

    test('decides the day; without it the copied quota does', () {
      final home = Home();
      final ledger = home.write(cs2, [
        credit('s1', day, {'active_min': 20, 'ended_at': at(day)}),
      ]);
      int? units(LockDay? lock) =>
          home.library(lock: lock).creditUnits(cs2, ledger, home.keyFile, day);
      expect(units(null), 20 * 45 ~/ 40);
      expect(units(const LockDay(0, 0)), 45);
      expect(units(const LockDay(60, 20)), 30);
      expect(units(const LockDay(45, 90)), 0);
    });

    test('is asked on the command line, and any failure is unknown', () {
      final home = Home();
      final guard = home.file('cs2-guard');
      final script = File('test/ask_lock.dart').absolute.path;
      String ask(String body) {
        guard.writeAsStringSync('#!/bin/sh\n$body\n');
        Process.runSync('chmod', ['+x', guard.path]);
        final done = Process.runSync(
          Platform.resolvedExecutable,
          [script, '$day'],
          environment: {
            'PATH': '${home.folder.path}:${Platform.environment['PATH']}',
          },
        );
        expect(done.exitCode, 0, reason: '${done.stderr}');
        return '${done.stdout}'.trim();
      }

      expect(
        ask(
          r'[ "$*" = "owed --day 2026-12-16 --days 1" ] && '
          """echo '[{"day": "2026-12-16", "asks": 40, "owed": 15}]'""",
        ),
        '40 15',
      );
      expect(ask('exit 3'), 'unknown');
      expect(ask(r"printf '\377'"), 'unknown');
    });
  });

  group('the focus project', () {
    const day = Day(2026, 11, 3);

    test('takes the place of its gates and pays what they paid', () {
      final library = Home().library(
        focus: (_) => const FocusProject(
          start: Day(2026, 11, 2),
          dailyMinutes: 120,
          replaces: {'leetcode', 'book', 'tutor'},
        ),
      );
      final registry = library.earnersFor(day);
      expect(registry.map((e) => e.name), ['workout', 'focus']);
      final plain = Home().library();
      final full = plain.resolve({
        'workout': 1,
        'leetcode': 1,
        'reading': 1,
        'tutor': 60,
      }, day: day);
      final focus = library.resolve({'workout': 1, 'focus': 120}, day: day);
      expect(focus.gamingMinutes, full.gamingMinutes);
      expect(focus.shutdownMinutes, full.shutdownMinutes);
      final half = library.resolve({'workout': 1, 'focus': 60}, day: day);
      expect(half.shutdownMinutes, lessThan(full.shutdownMinutes));
    });

    test('that fails or has no reader is none, and is logged once', () {
      final home = Home();
      final broken = home.library(focus: (_) => throw StateError('no file'));
      final names = home.library().earnersFor(day);
      expect(broken.earnersFor(day), names);
      expect(broken.earnersFor(day), names);
      expect(home.warnings, hasLength(1));
      expect(home.warnings.single, contains('no file'));
      home.warnings.clear();
      final none = EarnedTime(focus: null, log: home.warnings.add);
      expect(none.earnersFor(day), names);
      expect(none.earnersFor(day), names);
      expect(home.warnings, hasLength(1));
    });

    test('that asks for no minutes changes nothing', () {
      final library = Home().library(
        focus: (_) =>
            const FocusProject(start: day, dailyMinutes: 0, replaces: {'book'}),
      );
      expect(library.earnersFor(day), Home().library().earnersFor(day));
    });
  });
}
