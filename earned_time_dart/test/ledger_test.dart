/// Which rows count, and that no forged or odd row ever pays.
library;

import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

const Day day = Day(2026, 11, 24);

Row reviewed(
  Day day, {
  String? slug = 'two-sum',
  int hour = 20,
  String? id,
  Object? finished = #hour,
}) => credit(id ?? 'review:$slug', day, {
  'source': reviewSource,
  'finished_at': finished == #hour ? at(day, hour) : finished,
  'title_slug': ?slug,
});

void main() {
  late Home home;
  setUp(() => home = Home());

  bool? done(Earner earner, List<Object?> rows, {bool gateOff = false}) =>
      home.library().doneToday(
        earner,
        home.write(earner, rows),
        home.keyFile,
        gateOff: gateOff,
      );

  group('a ledger', () {
    test('needs a good key', () {
      final ledger = home.write(reading, []);
      bool? ask() => home.library().doneToday(reading, ledger, home.keyFile);
      expect(ask(), isFalse);
      home.keyFile.writeAsStringSync(' \n');
      expect(ask(), isNull);
      home.keyFile.deleteSync();
      expect(ask(), isNull);
      expect(home.warnings, hasLength(2));
    });

    test('that is missing is a no only where the gate says so', () {
      bool? ask(Earner earner) =>
          home.library().doneToday(earner, home.ledgerOf(earner), home.keyFile);
      expect(ask(reading), isFalse);
      expect(ask(leetcode), isNull);
    });

    test('that is broken cannot be checked', () {
      final ledger = home.write(reading, []);
      for (final text in ['', '{', '[]', '{"entries": {}}', '{"rows": []}']) {
        ledger.writeAsStringSync(text);
        expect(
          home.library().doneToday(reading, ledger, home.keyFile),
          isNull,
          reason: text,
        );
      }
      ledger.writeAsBytesSync([0xff, 0xfe, 0x00]);
      expect(home.library().doneToday(reading, ledger, home.keyFile), isNull);
    });

    test('pays only for a genuine row', () {
      final row = credit('r', day, {'bonus': '1', 'ended_at': at(day)});
      expect(done(reading, [row]), isTrue);
      expect(done(reading, [null, 4, 'x', row]), isTrue);
      expect(
        done(reading, [
          {...row}..remove('hmac'),
        ]),
        isFalse,
      );
      expect(
        done(reading, [
          {...row, 'day': '2026-11-23'},
        ]),
        isFalse,
      );
      expect(
        done(reading, [
          signed({...row}..remove('hmac'), [1]),
        ]),
        isFalse,
      );
    });

    test('with a time that is no moment pays nothing', () {
      for (final odd in ['nan', 'inf', '1e300', 'soon', null, true]) {
        final row = credit('r', day, {'bonus': '1', 'ended_at': odd});
        expect(done(reading, [row]), isFalse, reason: '$odd');
        final file = home.ledgerOf(reading);
        final library = home.library();
        expect(library.creditUnits(reading, file, home.keyFile, day), 0);
        expect(
          library.maturity(reading, file, home.keyFile, day).creditDays,
          0,
          reason: '$odd',
        );
      }
    });

    test('refuses an earner without a match', () {
      const odd = Earner(
        name: 'odd',
        label: 'Odd',
        gamingMinutes: 1,
        shutdownMinutes: 1,
      );
      expect(
        () => home.library().doneToday(odd, home.file('x'), home.keyFile),
        throwsArgumentError,
      );
    });
  });

  test('a solve in the bank pays only once the day charges it', () {
    final charge = credit('c', day, {'source': 'leetcode'}, kind: 'charge');
    expect(done(leetcode, [solve(day)]), isFalse);
    expect(done(leetcode, [solve(day)], gateOff: true), isTrue);
    expect(done(leetcode, [solve(day), charge]), isTrue);
  });

  test('a rest day must be declared before it begins', () {
    Row rest(String declared) =>
        credit('w', day, {'source': 'rest_day', 'declared_at': declared});
    expect(done(workout, [rest(at(day - 1, 23))]), isTrue);
    expect(done(workout, [rest(at(day, 0))]), isFalse);
  });

  test('a row that is written again never raises the credit', () {
    int? units(List<int> minutes) => home.library().creditUnits(
      tutor,
      home.write(tutor, [
        for (final m in minutes)
          credit('same', day, {'minutes': m, 'ended_at': at(day)}),
      ]),
      home.keyFile,
      day,
    );
    // Tuesday: 15 minutes are worth all 60 units.
    expect(units([10]), 40);
    expect(units([10, 10]), 40);
    expect(units([10, 3]), 12);
    expect(units([1 << 62, 1 << 62]), 60);
  });

  group('a review', () {
    int? units(List<Object?> reviews, List<Object?>? solves) {
      if (solves != null) home.write(leetcode, solves);
      final ledger = home.write(review, reviews);
      return home.library().creditUnits(review, ledger, home.keyFile, day);
    }

    final solved = solve(day, slug: 'two-sum', hour: 10);

    test('pays with an accepted solution behind it', () {
      expect(units([reviewed(day)], [solved]), 1);
      expect(units([reviewed(day)], [solve(day - 13, slug: 'two-sum')]), 1);
    });

    test('pays nothing without one', () {
      for (final (why, guard) in [
        ('none', <Object?>[]),
        ('junk', [null, 3, 'x']),
        ('another problem', [solve(day, slug: 'lru-cache')]),
        ('too old', [solve(day - 15, slug: 'two-sum')]),
        ('after the review', [solve(day, slug: 'two-sum', hour: 21)]),
        ('granted', [solve(day, slug: 'two-sum', source: 'manual')]),
        (
          'forged',
          [
            {...solved, 'amount': 2},
          ],
        ),
        (
          'a charge',
          [
            credit('c', day, {
              'source': 'leetcode',
              'title_slug': 'two-sum',
              'submitted_at': at(day, 10),
            }, kind: 'charge'),
          ],
        ),
      ]) {
        expect(units([reviewed(day)], guard), 0, reason: why);
      }
    });

    test('pays once ever for a problem', () {
      final first = reviewed(day - 5, id: 'a');
      expect(units([reviewed(day, id: 'b'), first], [solved]), 0);
      // A review without a time does not use the problem up.
      final timeless = reviewed(day - 5, id: 'a', finished: null);
      expect(units([timeless, reviewed(day, id: 'b')], [solved]), 1);
    });

    test('without a slug or a time pays nothing and warns', () {
      expect(units([reviewed(day, slug: null)], [solved]), 0);
      expect(units([reviewed(day, finished: 'soon')], [solved]), 0);
      expect(home.warnings, [
        contains('no title_slug'),
        contains('no usable finished_at'),
      ]);
    });

    test('reads the guard only when there is a review to check', () {
      expect(units([], null), 0);
      expect(home.warnings, isEmpty);
      expect(units([reviewed(day)], null), isNull);
    });

    test('finds the guard under the same home or not at all', () {
      File? guard(String path) => guardLedgerFor(File(path), review);
      expect(guard('/h/$reviewLedger')!.path, '/h/$guardLedger');
      expect(guard('/h/other.json'), isNull);
      expect(guard('ledger.json'), isNull);
      expect(leetcode.ledger, guardLedger);
    });
  });

  group('progress', () {
    Row fact(Object? done, Object? target, {String source = 'leetcode'}) =>
        credit('p:$done', day, {
          'source': source,
          'for_day': '$day',
          'done': done,
          'target': target,
        }, kind: 'progress');
    Progress? read(List<Object?> rows, {bool gateOff = false}) =>
        home.library().readProgress(
          leetcode,
          home.write(leetcode, rows),
          home.keyFile,
          day,
          gateOff: gateOff,
        );

    test('is the last good row, whole', () {
      expect(read([fact('1', '3'), fact('2', '5')]), (done: 2, target: 5));
      expect(read([fact('1', '3'), fact('2', '0')]), (done: 1, target: 3));
      expect(read([fact('9', '3')]), (done: 3, target: 3));
      expect(read([fact('1', '3')], gateOff: true), isNull);
    });

    test('takes no odd number and no forged row', () {
      for (final odd in ['', '-1', '1.5', ' 1', '٣', '1234567890', 1, null]) {
        expect(read([fact(odd, '3')]), isNull, reason: '$odd');
      }
      expect(
        read([
          {...fact('1', '3'), 'amount': 5},
        ]),
        isNull,
      );
      expect(read([fact('1', '3', source: 'reading')]), isNull);
    });
  });
}
