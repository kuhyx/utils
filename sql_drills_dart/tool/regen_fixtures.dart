import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/sql_drills.dart';
import 'package:sql_drills/src/spec.dart';

import 'embed_fixtures.dart';

const String _solutions = '../sql_drills/sql_drills/tests/solutions';

/// Runs the solution, or the query to predict, of every built-in drill, and
/// stores what MySQL prints. It needs docker.
Future<void> main() async {
  final engine = SqlDrills().engine(Dialect.mysql);
  await engine.ensureRunning();
  for (final id in fixtureNames()) {
    final folder = '$fixturesFolder/$id';
    final meta = File('$folder/meta.json');
    final info = pythonJsonDecode(meta.readAsStringSync())! as Map;
    final reference = info['kind'] == 'predict'
        ? File('$folder/query.sql')
        : File('$_solutions/$id.sql');
    await engine.sandbox(File('$folder/schema.sql').readAsStringSync(), (
      box,
    ) async {
      box as MysqlSandbox;
      final done = await box.execute(reference.readAsStringSync());
      final tables = await box.tables();
      if (!done.ok) {
        info['error_code'] = done.code;
        info['error_message'] = done.error;
      }
      meta.writeAsStringSync('${pythonJsonEncode(info)}\n');
      File('$folder/expected.txt').writeAsStringSync(
        done.ok ? printedRows(done.rows) : 'ERROR ${done.code}\n',
      );
      File(
        '$folder/tables.json',
      ).writeAsStringSync('${tablesJson(tables, indent: 1)}\n');
    });
    stdout.writeln(id);
  }
  embedFixtures();
}
