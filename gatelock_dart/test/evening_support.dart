import 'dart:convert';
import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:freedays/freedays.dart';
import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:sickdays/sickdays.dart';

import 'twin.dart';

/// The key of the test ledgers.
const List<int> key = [1, 2, 3, 65];

/// The ledger of each rung, under the home folder.
final Map<String, String> ledgers = {
  for (final earner in EarnedTime(focus: (_) => null).earnersFor(day))
    if (kEveningChain.contains(earner.name)) earner.name: earner.ledger!,
};

/// A Tuesday: the tutor asks for 15 minutes.
const Day day = Day(2026, 11, 17);

/// The evening of [day].
final DateTime evening = DateTime(2026, 11, 17, 20, 30);

/// [row] with its signature.
Map<String, Object?> signed(Map<String, Object?> row) => {
  ...row,
  'hmac': rowSignature(row, key),
};

/// The unix time of an hour of [day].
double stamp([int hour = 19]) => secondsOf(DateTime(2026, 11, 17, hour));

/// Reading that earned the bonus.
Map<String, Object?> readingRow() => signed({
  'kind': 'credit',
  'entry_id': 'r1',
  'detail': {'bonus': '1', 'ended_at': stamp()},
});

/// Time with the tutor.
Map<String, Object?> tutorRow(int minutes) => signed({
  'kind': 'credit',
  'entry_id': 's-m$minutes',
  'detail': {'minutes': minutes, 'ended_at': stamp()},
  'day': '$day',
});

/// A charge of LeetCode; the source `leetcode` pays, the others only settle.
Map<String, Object?> chargeRow(String source, [Day on = day]) => signed({
  'kind': 'charge',
  'entry_id': 'charge:$on',
  'day': '$on',
  'detail': {'source': source},
});

/// A home folder with ledgers, a key and two pools.
class EveningHome {
  /// A new home with only a key.
  new() {
    keyFile.writeAsBytesSync(key);
  }

  /// The folder.
  final Directory dir = tempFolder();

  /// Every warning.
  final List<String> warnings = [];

  /// The clock.
  DateTime now = evening;

  /// The key.
  late final File keyFile = File('${dir.path}/key');

  /// The free days.
  late final FreeDays free = FreeDays(
    directory: Directory('${dir.path}/free'),
    clock: () => now,
    log: warnings.add,
    isSickDay: (_) async => false,
  );

  /// The sick days.
  late final SickDays sick = SickDays(
    directory: Directory('${dir.path}/sick'),
    clock: () => now,
    log: warnings.add,
    isFreeDay: (_) async => false,
  );

  /// The chain over this home, with the ceiling and the registry of [earned].
  EveningChain chain({EarnedTime? earned}) => EveningChain(
    home: dir,
    keyFile: keyFile,
    earned: earned ?? EarnedTime(focus: (_) => null, log: warnings.add),
    isFreeDay: free.isFreeDay,
    isSickDay: sick.isSickDay,
    clock: () => now,
    warn: warnings.add,
  );

  /// The ledger of [rung].
  File ledger(String rung) => File('${dir.path}/${ledgers[rung]}');

  /// Writes [rows] as the ledger of [rung].
  void write(String rung, List<Object?> rows) => ledger(rung)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'entries': rows}));

  /// Pays [rung].
  void pay(String rung) => write(rung, [
    switch (rung) {
      'reading' => readingRow(),
      'tutor' => tutorRow(15),
      _ => chargeRow('leetcode'),
    },
  ]);

  /// Pays every rung.
  void payAll() => kEveningChain.forEach(pay);
}
