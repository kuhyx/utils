@TestOn('linux')
library;

import 'dart:math';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'evening_support.dart';
import 'twin.dart';

void main() {
  test('an evening asks for what Python asks', () async {
    final twin = await Twin.start();
    final random = Random(656);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final seen = <String, int>{};

    for (var i = 0; i < 1500; i++) {
      final home = EveningHome();
      final start = Day(2026, pick([10, 11, 12]), 1 + random.nextInt(28));
      final on = pick([start, start, Day(2027, 1 + random.nextInt(12), 5)]);
      home.now = DateTime(
        on.year,
        on.month,
        on.day,
        pick([0, 18, 20, 21, 22, 22, 22, 23]),
        random.nextInt(60),
        random.nextInt(60),
      );
      if (random.nextInt(8) == 0) await home.free.mark(on);
      if (random.nextInt(8) == 0) await home.sick.add(on);
      Map<String, Object?> row(String rung) {
        final at = home.now.subtract(Duration(minutes: random.nextInt(1500)));
        final ended = secondsOf(at);
        final made = signed({
          'kind': pick(['credit', 'charge', 'charge', 'x']),
          'entry_id': 'e${random.nextInt(4)}',
          'day': pick<Object?>(['$on', '$on', '${Day.of(at)}', 5, null]),
          'created_at': ended,
          'detail': switch (rung) {
            'reading' => {
              'bonus': pick<Object>(['1', '1', '0', 1]),
              'ended_at': pick<Object>([ended, ended, '$ended', 'x']),
            },
            'tutor' => {
              'minutes': pick<Object?>([5, 14, 15, 40, 90, '15', null]),
              'ended_at': ended,
            },
            _ => {
              'source': pick(['leetcode', 'leetcode', 'escape', 'outage']),
              'solved_at': ended,
            },
          },
        });
        return random.nextInt(6) == 0 ? {...made, 'hmac': 'f' * 64} : made;
      }

      for (final rung in kEveningChain) {
        if (random.nextInt(10) == 0) continue;
        home.write(rung, [
          for (var n = random.nextInt(4); n > 0; n--) row(rung),
          if (random.nextInt(12) == 0) 'not a row',
        ]);
        if (random.nextInt(12) == 0) {
          home
              .ledger(rung)
              .writeAsStringSync(
                pick(['', '{', '[]', '{}', '{"entries": {}}', '5']),
              );
        }
      }
      if (random.nextInt(15) == 0) home.keyFile.deleteSync();
      if (random.nextInt(25) == 0) home.keyFile.writeAsStringSync(' \n');

      final chain = home.chain();
      final verdict = await chain.evaluate(home.now);
      final mine = [
        verdict.stoodDown?.name ?? '',
        verdict.todo,
        verdict.unchecked,
        chain.cutoffFor(on),
      ];
      expect(
        mine,
        await twin.call('evening', {
          'path': home.dir.path,
          'now': secondsOf(home.now),
        }),
        reason: '$i ${home.now} ${home.dir.path} ${home.warnings}',
      );
      final kind =
          '${verdict.stoodDown?.name} ${verdict.todo.length}'
          ' ${verdict.unchecked.length}';
      seen[kind] = (seen[kind] ?? 0) + 1;
    }
    // Free, sick, late and every number of unpaid and unknown rungs came up.
    expect(seen.length, greaterThan(10), reason: '$seen');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
