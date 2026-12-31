import 'dart:convert';
import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

/// The key every row here is signed with.
const List<int> key = [107, 117, 104, 121];

/// [day] at [hour] local, as the gates write a time.
String at(Day day, [int hour = 12]) =>
    '${secondsOf(DateTime(day.year, day.month, day.day, hour))}';

/// [row] with its signature.
Row signed(Row row, [List<int> by = key]) => {
  ...row,
  'hmac': rowSignature(row, by),
};

/// A genuine credit row.
Row credit(
  String id,
  Day day,
  Map<String, Object?> detail, {
  String kind = 'credit',
  Object? amount = 1,
}) => signed({
  'kind': kind,
  'entry_id': id,
  'day': '$day',
  'amount': amount,
  'detail': detail,
});

/// A solve as leetcode-guard signs it.
Row solve(Day day, {String? slug, int hour = 12, String source = 'leetcode'}) =>
    credit('ac:$slug:$day:$hour', day, {
      'source': source,
      'submitted_at': at(day, hour),
      'title_slug': ?slug,
    });

/// A home folder of its own for one test, with a key and an empty log.
class Home {
  Home() : folder = Directory.systemTemp.createTempSync('earned_time') {
    addTearDown(() => folder.deleteSync(recursive: true));
    keyFile.writeAsBytesSync([...key, 10]);
  }

  final Directory folder;

  /// What the library warned about.
  final List<String> warnings = [];

  File get keyFile => file('hmac.key');

  File file(String path) => File('${folder.path}/$path');

  File ledgerOf(Earner earner) => file(earner.ledger!);

  /// Writes [rows] as the ledger of [earner].
  File write(Earner earner, List<Object?> rows) => ledgerOf(earner)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'entries': rows}));

  EarnedTime library({FocusLookup? focus, LockDay? lock, DateTime? now}) =>
      EarnedTime(
        focus: focus ?? (_) => null,
        lock: (_) => lock,
        leisurePath: file('leisure_from').path,
        sevenPath: file('seven_from').path,
        clock: () => now ?? DateTime(2026, 11, 24, 22),
        log: warnings.add,
      );
}
