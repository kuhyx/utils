@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late File file;
  late LogIntegrity signer;
  late List<String> warnings;
  late List<Duration> naps;
  var now = DateTime(2026, 9, 19, 9);
  setUp(() {
    final dir = tempFolder();
    file = File('${dir.path}/morning_session.json');
    warnings = [];
    naps = [];
    now = DateTime(2026, 9, 19, 9);
    final key = File('${dir.path}/key')..writeAsStringSync('1' * 32);
    signer = LogIntegrity(keyFile: key, warn: warnings.add);
  });

  void write({String date = '2026-09-19'}) {
    final until = DateTime(2026, 9, 19, 11).toUtc().toIso8601String();
    final entry = <String, Object?>{
      'date': date,
      'outcome': 'completed',
      'exempt_until': until,
    };
    entry['hmac'] = signer.sign(entry);
    file.writeAsStringSync(jsonEncode(entry));
  }

  Future<MorningSkip?> skip({
    bool wait = true,
    Duration retry = const Duration(seconds: 10),
    void Function()? onNap,
  }) => morningSkip(
    wait: wait,
    file: file,
    integrity: signer,
    retry: retry,
    clock: () => now,
    sleep: (nap) async {
      naps.add(nap);
      now = now.add(nap);
      onNap?.call();
    },
    warn: warnings.add,
  );

  test('a completed morning is a skip until the signed time', () async {
    write();
    expect('${await skip()}', 'completed session, no lock until 11:00');
    now = DateTime(2026, 9, 19, 11);
    expect(await skip(), isNull);
  });

  test('it waits in the morning, then warns', () async {
    expect(await skip(), isNull);
    expect(naps, [kMorningPoll, kMorningPoll]);
    expect(warnings.single, contains('wake-alarm-session.timer'));
  });

  test('a file that comes during the wait counts', () async {
    write(date: '2026-09-18');
    expect(await skip(onNap: write), isNotNull);
    expect(naps, hasLength(1));
  });

  test('it never waits when asked not to, or outside the morning', () async {
    expect(await skip(wait: false), isNull);
    expect(await skip(retry: Duration.zero), isNull);
    now = DateTime(2026, 9, 19, 14);
    expect(await skip(), isNull);
    expect(naps, isEmpty);
  });

  test('a file that is a folder or not UTF-8 is no skip', () async {
    file.writeAsBytesSync([0xff, 0xfe]);
    expect(await skip(wait: false), isNull);
    file.deleteSync();
    Directory(file.path).createSync();
    expect(await skip(wait: false), isNull);
    expect(warnings, hasLength(2));
  });

  test('the wait is longer than the retry of wake-alarm', () {
    expect(kMorningRetry.inSeconds, greaterThanOrEqualTo(180));
  });
}
