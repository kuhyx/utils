/// Runs the Python twin on the same files, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:holds/holds.dart';
import 'package:test/test.dart';

const String driver = '''
import json, sys
from datetime import datetime
import holds
at = datetime.fromisoformat
def show(h):
    return None if h is None else h.to_row()
for line in sys.stdin:
    op, *a = json.loads(line)
    try:
        if op == "add": out = show(holds.add(at(a[0]), at(a[1]), a[2], now=at(a[3])))
        elif op == "remove": out = holds.remove(a[0], now=at(a[1]))
        elif op == "active": out = show(holds.active(at(a[0])))
        else:
            out = holds.next_change(at(a[0]))
            out = out and out.isoformat(timespec="minutes")
    except holds.HoldsError as exc:
        out = "refused: " + str(exc)
    print(json.dumps(out))
''';

String minutes(DateTime t) => t.toIso8601String().substring(0, 16);

Object? runDart(Holds holds, List<String> call) {
  final [op, ...a] = call;
  const at = DateTime.parse;
  try {
    switch (op) {
      case 'add':
        return holds.add(at(a[0]), at(a[1]), a[2], now: at(a[3])).toRow();
      case 'remove':
        holds.remove(a[0], now: at(a[1]));
        return null;
      case 'active':
        return holds.active(now: at(a[0]))?.toRow();
      default:
        final next = holds.nextChange(now: at(a[0]));
        return next == null ? null : minutes(next);
    }
  } on HoldsException catch (error) {
    return 'refused: ${error.message}';
  }
}

void main() {
  final twin = Directory('../holds/holds');
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('holds_twin'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<List<Object?>> runPython(File file, List<List<String>> calls) async {
    final process = await Process.start(
      'python3',
      ['-c', driver],
      environment: {
        'HOLDS_DATA': file.path,
        'PYTHONPATH': twin.parent.absolute.path,
      },
    );
    calls.map(jsonEncode).forEach(process.stdin.writeln);
    await process.stdin.close();
    final errors = process.stderr.transform(utf8.decoder).join();
    final out = await process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map(jsonDecode)
        .toList();
    expect(await process.exitCode, 0, reason: await errors);
    return out;
  }

  const now = '2026-11-03T21:00:00';
  // Zażółć: Python escapes it. The last week holds both clock changes.
  const calls = [
    [
      'add',
      '2026-11-04T17:00',
      '2026-11-04T20:00',
      'Zażółć "gęślą" 🙂\t\x7f/',
      now,
    ],
    ['add', '2026-11-04T19:00', '2026-11-04T21:00', 'it overlaps that', now],
    ['add', '2026-11-04T20:00', '2026-11-05T11:00', '  fifteen hours  ', now],
    ['add', '2026-11-06T08:00', '2026-11-06T23:01', 'a minute too long', now],
    ['add', '2026-11-08T23:59', '2026-11-09T01:00', 'Sunday night late', now],
    ['add', '2026-11-07T09:00', '2026-11-07T10:00', 'the fourth of them', now],
    ['add', '2026-11-09T09:00', '2026-11-09T10:00', '🙂🙂🙂🙂🙂🙂🙂🙂🙂', now],
    [
      'add',
      '2026-11-09T09:00',
      '2026-11-09T10:00',
      '🙂🙂🙂🙂🙂🙂🙂🙂🙂🙂',
      now,
    ],
    ['add', '2026-11-03T21:29', '2026-11-03T22:00', 'too little lead', now],
    ['add', '2027-01-01T09:00', '2027-01-01T10:00', 'ISO week 53 of 2026', now],
    ['add', '2027-03-27T22:00', '2027-03-28T13:00', 'spring clock change', now],
    ['add', '2027-10-30T22:00', '2027-10-31T13:00', 'autumn clock change', now],
    ['active', '2026-11-04T16:59'],
    ['active', '2026-11-04T17:00'],
    ['active', '2026-11-04T20:00'],
    ['active', '2027-10-31T12:59'],
    ['next', now],
    ['next', '2026-11-04T18:00'],
    ['next', '2027-11-01T00:00'],
    ['remove', '20261104T1700-nope', now],
    ['remove', '20261104T2000-fifteen-hours', '2026-11-04T20:00'],
    ['remove', '20261104T2000-fifteen-hours', now],
  ];

  test('the same calls give the same answers and the same bytes', () async {
    final (pyFile, dartFile) = (
      File('${tmp.path}/py.json'),
      File('${tmp.path}/dart.json'),
    );
    final python = await runPython(pyFile, calls);
    final holds = Holds(file: dartFile);
    for (final (index, call) in calls.indexed) {
      expect(runDart(holds, call), python[index], reason: '$call');
    }
    expect(dartFile.readAsBytesSync(), pyFile.readAsBytesSync());
  }, skip: twin.existsSync() ? false : 'the Python twin is gone');

  test('each side goes on from the file of the other', () async {
    final file = File('${tmp.path}/shared.json');
    final holds = Holds(file: file);
    for (final call in calls) {
      final before = file.existsSync() ? file.readAsBytesSync() : null;
      final [python] = await runPython(file, [call]);
      final after = file.existsSync() ? file.readAsBytesSync() : null;
      if (before == null) {
        file.deleteSync();
      } else {
        file.writeAsBytesSync(before);
      }
      expect(runDart(holds, call), python, reason: '$call');
      expect(file.readAsBytesSync(), after);
    }
  }, skip: twin.existsSync() ? false : 'the Python twin is gone');
}
