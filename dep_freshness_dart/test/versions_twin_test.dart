/// Runs the Python twin on the same versions, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dep_freshness/src/versions.dart';
import 'package:test/test.dart';

const String _driver = '''
import json, sys
from dep_freshness import versions as v
json.dump([[v.behind(a, b), v.behind(b, a), v.is_prerelease(a), v.exact_pin(a),
  v.newest_stable([a, b, c]), v.reference([a, b, c]),
  v.newest_per_generation([a, b, c])] for a, b, c in json.load(sys.stdin)],
  sys.stdout)
''';

const List<String> _parts = [
  '1', '2', '0', '10', '.', '.0', '.1', '-', '+', 'v', 'a1', 'b2', 'rc1', //
  '.post1', '.dev3', '-beta.1', '-alpha', '+build.5', '+7', '1!', ' ', '==',
  'natural-', '-rev197-1.25.0', '^', '>=', '.x', '-20260101120000-abcdef', 'r',
];

void main() {
  test('20000 random triples are read and ordered as in Python', () async {
    final random = Random(int.parse(Platform.environment['SEED'] ?? '1'));
    String version() {
      final out = StringBuffer(random.nextInt(6) == 0 ? 'v' : '');
      if (random.nextInt(5) == 0) {
        return '${out}v${random.nextInt(3)}-rev${random.nextInt(9)}-1.'
            '${random.nextInt(3)}';
      }
      if (random.nextInt(5) != 0) {
        out.write('${random.nextInt(3)}.${random.nextInt(3)}');
      }
      for (var i = random.nextInt(4); i > 0; i--) {
        out.write(_parts[random.nextInt(_parts.length)]);
      }
      return '$out';
    }

    final cases = [
      for (var i = 0; i < 20000; i++) [version(), version(), version()],
    ];
    final process = await Process.start('python3', [
      '-c',
      _driver,
    ], workingDirectory: '..');
    final out = process.stdout.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode(cases));
    await process.stdin.close();
    final theirs = jsonDecode(await out) as List;
    for (final (i, abc) in cases.indexed) {
      final [a, b, _] = abc;
      final mine = [
        behind(a, b), behind(b, a), isPrerelease(a), exactPin(a), //
        newestStable(abc), reference(abc), newestPerGeneration(abc),
      ];
      expect(mine, theirs[i], reason: '$abc');
    }
  });
}
