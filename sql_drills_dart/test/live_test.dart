@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:sql_drills/sql_drills.dart';
import 'package:test/test.dart';

/// Runs in Python what the arguments say: `key dialect`, the query is stdin.
const String _python = '''
import json, sys
sys.path.insert(0, "../sql_drills")
import sql_drills as sd
done = []
for key, sql, dialect in json.load(sys.stdin):
    got = sd.run(key, sql, dialect)
    done.append([got.ok, got.match, got.error, got.columns, got.rows])
print(json.dumps(done))
''';

const List<String> _wrong = [
  ...['SELECT * FROM nowhere', 'SELEC 1', 'SELECT 1, NULL, 2.50', r'\! id'],
  ...["SELECT 'é', 'a b', '', CURRENT_DATE", 'SELECT 1 AS a; SELECT 2 AS b'],
];

/// Without the random names of the databases.
String _masked(Object? answer) =>
    jsonEncode(answer).replaceAll(RegExp('(?<=drill_|u_)[0-9a-f]{8}'), 'NAME');

void main() {
  test(
    'the real databases give both twins the same',
    () async {
      final drills = SqlDrills();
      const solutions = '../sql_drills/sql_drills/tests/solutions';
      final asked = [
        for (final dialect in Dialect.values) ...[
          for (final meta in drills.list())
            if (meta.source == 'builtin')
              [
                meta.id,
                drills.drill(meta.id).query ??
                    File('$solutions/${meta.id}.sql').readAsStringSync(),
                dialect.name,
              ],
          for (final sql in _wrong) ['01_pivot_sum', sql, dialect.name],
        ],
      ];
      for (final dialect in Dialect.values) {
        await drills.engine(dialect).ensureRunning();
      }
      final python = await Process.start('python3', ['-c', _python]);
      python.stdin.write(jsonEncode(asked));
      await python.stdin.close();
      final theirs =
          jsonDecode(await python.stdout.transform(utf8.decoder).join())
              as List<Object?>;
      for (final (at, [key, sql, dialect]) in asked.indexed) {
        final got = await drills.run(key, sql, dialect: Dialect.of(dialect));
        expect(
          _masked([got.ok, got.match, got.error, got.columns, got.rows]),
          _masked(theirs[at]),
          reason: '$dialect $key: $sql',
        );
        if (dialect == 'mysql' && at < asked.length ~/ 2 - _wrong.length) {
          expect(got.match, isTrue, reason: key);
        }
      }
    },
    skip: Platform.environment['LIVE'] == null
        ? 'LIVE=1 starts the two real containers'
        : false,
  );
}
