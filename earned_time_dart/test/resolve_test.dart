/// The sums of a day, the trust in a gate, the pace of a year, the command.
library;

import 'dart:convert';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Home home;
  setUp(() => home = Home());

  group('a resolved day', () {
    const day = Day(2026, 11, 24);

    test('before the ladder is the old base plus its terms', () {
      final library = home.library();
      const old = Day(2026, 9, 25);
      final none = library.resolve({
        for (final e in earners) e.name: 0,
      }, day: old);
      expect(none.gamingMinutes, gamingBaseMinutes);
      expect(none.shutdownMinutes, shutdownBaseMinutes);
      final all = library.resolve({
        for (final e in earners) e.name: 9,
      }, day: old);
      expect(all.gamingMinutes, gamingCeilingMinutes);
      expect(all.shutdownMinutes, shutdownCeilingMinutes);
      expect(library.baseFor(const Day(2026, 10, 1)).gamingMinutes, 4 * 60);
    });

    test('keeps an unknown answer, counts a negative one as 0', () {
      final res = home.library().resolve({
        'workout': null,
        'leetcode': -3,
      }, day: day);
      expect(res.term('workout').answer, isNull);
      expect(res.term('leetcode').answer, 0);
      expect(res.term('reading').shutdownMinutes, 0);
      // reading, tutor and review had no answer.
      expect(home.warnings, hasLength(3));
      expect(() => res.term('anki'), throwsArgumentError);
    });

    test('refuses a name that no registry has', () {
      expect(
        () => home.library().resolve({'chess': 1}, day: day),
        throwsArgumentError,
      );
    });

    test('pays a share for a part, and in full for a yes', () {
      Term term(int? answer, Progress? progress) =>
          home.library().termFor(leetcode, day, answer, progress: progress);
      final full = term(1, null).shutdownMinutes;
      const part = (done: 1, target: 3);
      expect(term(0, part).shutdownMinutes, full ~/ 3);
      expect(term(1, part).shutdownMinutes, full);
      expect(term(null, part).shutdownMinutes, 0);
    });

    test('pays a review only by its progress', () {
      Term term(int? answer, [Progress? progress, Day on = day]) =>
          home.library().termFor(review, on, answer, progress: progress);
      expect(term(1, null, day - 1).shutdownMinutes, reviewShutdownMinutes);
      expect(term(1).shutdownMinutes, 0);
      expect(home.warnings.single, contains('no progress row'));
      expect(term(1, (done: 1, target: 2)).shutdownMinutes, 10);
      expect(term(0, (done: 1, target: 2)).shutdownMinutes, 0);
    });

    test('is lifted when he is sick, never lowered', () {
      final library = home.library();
      final low = {for (final e in library.earnersFor(day)) e.name: 0};
      final well = library.resolve(low, day: day);
      final sick = library.resolve(low, day: day, sick: true);
      expect(sick.shutdownMinutes, sickShutdownFloorMinutes);
      expect(sick.sickLiftMinutes, sick.shutdownMinutes - well.shutdownMinutes);
    });

    test('is a normal day from the switch, sick or not', () {
      final library = home.library();
      final low = {
        for (final e in library.earnersFor(sickNormalFrom)) e.name: 0,
      };
      final well = library.resolve(low, day: sickNormalFrom);
      final sick = library.resolve(low, day: sickNormalFrom, sick: true);
      expect(sick.sick, isTrue);
      expect(sick.sickLiftMinutes, 0);
      expect(sick.shutdownMinutes, well.shutdownMinutes);
    });
  });

  group('CS2', () {
    int paid(int minutes, LockDay? lock, {Day day = cs2PlayedFrom}) =>
        cs2.match!.dayUnits!(cs2, minutes, day, (_) => lock);

    test('pays a banked day, and an unasked one only for play', () {
      const sick = LockDay(0, 0);
      expect(paid(0, sick), 0);
      expect(paid(20, sick), 20 * 45 ~/ 80);
      expect(paid(80, sick), 45);
      expect(paid(0, const LockDay(85, 0)), 45);
      expect(paid(0, const LockDay(85, 85)), 0);
      expect(paid(0, const LockDay(139, 30)), 109 * 45 ~/ 139);
      expect(paid(20, const LockDay(85, 0)), 45);
      expect(paid(0, sick, day: cs2PlayedFrom - 1), 45);
    });
  });

  group('a cut', () {
    const start = Day(2026, 10, 1);

    test('waits for the first credit, but a lost ledger does not help', () {
      expect(penaltyStart(reading, start + 9), start + 10);
      expect(penaltyStart(reading, null), const Day(2026, 10, 3));
      expect(penaltyStart(cs2, null), isNull);
      expect(penaltyStart(cs2, cs2From - 9), cs2From);
      expect(penaltyStart(workout, start), isNull);
      expect(isPenalised(cs2, cs2From, null), isTrue);
      expect(isPenalised(cs2, cs2From, {'cs2': null}), isFalse);
      expect(isPenalised(reading, start + 2, const {}), isTrue);
      expect(isPenalised(reading, start + 1, const {}), isFalse);
    });
  });

  group('maturity', () {
    const today = Day(2026, 11, 24);
    Maturity judge(Earner earner, List<Object?> rows) => home
        .library()
        .maturity(earner, home.write(earner, rows), home.keyFile, today);
    List<Row> solves(Day first, int count) => [
      for (var i = 0; i < count; i++) solve(first + i),
    ];

    test('needs both the days and the age', () {
      final mature = judge(leetcode, solves(today - 21, 14));
      expect((mature.level, mature.creditDays), (Level.mature, 14));
      expect(judge(leetcode, solves(today - 21, 13)).level, Level.maturing);
      expect(judge(leetcode, solves(today - 20, 14)).level, Level.maturing);
      expect(judge(leetcode, []).level, Level.fresh);
    });

    test('stays new until kuhy confirms the gate', () {
      final verdict = judge(cs2, [
        for (var i = 0; i < 30; i++)
          credit('s$i', today - i, {
            'active_min': 9,
            'ended_at': at(today - i),
          }),
      ]);
      expect((verdict.level, verdict.creditDays), (Level.fresh, 30));
    });

    test('counts no future, repeated or granted row', () {
      final row = solve(today - 3);
      final verdict = judge(leetcode, [
        row,
        row,
        solve(today + 1),
        solve(today - 5, source: 'manual'),
        credit('manual:x', today - 6, {'submitted_at': at(today - 6)}),
        credit('zero', today - 7, {'submitted_at': at(today - 7)}, amount: 0),
      ]);
      expect((verdict.creditRows, verdict.firstCredit), (1, today - 3));
    });
  });

  group('the year', () {
    test('asks for more after a short day, not less after a long one', () {
      final next = paceFrom + 1;
      final ask = askOn(const {}, paceFrom)!;
      final met = askOn({paceFrom: ask}, next)!;
      expect(askOn({paceFrom: ask + 500}, next), met);
      expect(askOn(const {}, next), greaterThanOrEqualTo(met));
      expect(askOn(const {}, paceFrom - 1), isNull);
    });

    test('meets its target when every ask is met', () {
      final asks = yearAsks(
        const {},
        const Day(2027, 12, 31),
        metFrom: paceFrom,
      );
      final total = asks.entries
          .where((entry) => entry.key.year == 2027)
          .fold(0, (sum, entry) => sum + entry.value);
      expect(total, yearTargetMinutes);
    });

    test('asks 90 more a week early in 2027, and less from April', () {
      final asks = yearAsks(
        const {},
        const Day(2027, 12, 31),
        metFrom: paceFrom,
      );
      const sunday = Day(2027, 1, 3);
      const april = Day(2027, 4, 1);
      expect([asks[sunday - 1], asks[sunday], asks[sunday + 2]], [71, 93, 28]);
      int week(Day first) => [
        for (var i = 0; i < 7; i++) asks[first + i]!,
      ].fold(0, (a, b) => a + b);
      expect(week(sunday), closeTo(378, 4));
      expect(week(april), closeTo(259, 2));
    });

    test('counts only the extra that was done, and only from April', () {
      const april = Day(2027, 4, 1);
      final done = yearAsks(const {}, april - 1, metFrom: paceFrom);
      final some = {...done, const Day(2027, 1, 3): 71};
      // The same asks all quarter, whether the extra was done or not.
      expect(yearAsks(some, april - 1), yearAsks(done, april - 1));
      int left(Map<Day, int> totals) => yearAsks(
        totals,
        const Day(2027, 12, 31),
        metFrom: april,
      ).entries.fold(0, (a, e) => e.key >= april ? a + e.value : a);
      expect(left(some) - left(done), 22);
    });

    test('prices the tutor by the ledger; an unread one pays nothing', () {
      final library = home.library();
      const day = Day(2026, 12, 16);
      final ask = library.tutorQuotaOn(
        home.ledgerOf(tutor),
        home.keyFile,
        day,
      )!;
      final ledger = home.write(tutor, [
        credit('t', day, {'minutes': ask, 'ended_at': at(day)}),
      ]);
      expect(library.creditUnits(tutor, ledger, home.keyFile, day), 60);
      ledger.writeAsStringSync('{');
      expect(library.creditUnits(tutor, ledger, home.keyFile, day), isNull);
    });
  });

  group('the command', () {
    (int, String, String) run(List<String> arguments) {
      final (out, err) = (StringBuffer(), StringBuffer());
      final code = runCli(
        arguments,
        home.library(),
        home: home.folder,
        keyFile: home.keyFile,
        out: out,
        err: err,
      );
      return (code, '$out', '$err');
    }

    test('writes a table or JSON for today by default', () {
      home.write(leetcode, [solve(const Day(2026, 11, 20))]);
      final (code, table, _) = run(['maturity']);
      expect(code, 0);
      expect(table, startsWith('gate maturity on 2026-11-24\n'));
      expect(
        table,
        contains(RegExp('^leetcode +maturing +1 ', multiLine: true)),
      );
      final (_, json, _) = run(['maturity', '--json', '--day=2026-11-19']);
      final report = jsonDecode(json) as Map<String, Object?>;
      expect(report['day'], '2026-11-19');
      expect(report['not_classified'], notClassified);
      final gates = (report['gates']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(gates.firstWhere((g) => g['gate'] == 'leetcode')['level'], 'new');
      expect(gates.map((g) => g['gate']), isNot(contains('focus')));
    });

    test('refuses bad arguments', () {
      for (final bad in [
        <String>[],
        ['verdict'],
        ['maturity', '--day'],
        ['maturity', '--day', 'soon'],
        ['maturity', '--all'],
      ]) {
        final (code, out, err) = run(bad);
        expect((code, out), (2, ''), reason: '$bad');
        expect(err, contains('earned_time: error: '));
      }
      expect(run(['--help']).$1, 0);
    });
  });
}
