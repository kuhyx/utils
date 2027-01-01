import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/mysql.dart';

const String _howToPredict = '''
Predict the exact output of the query before running it: one grid row per
result row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`
in the first cell.''';

const List<String> _texts = [
  ...['title', 'task_md', 'schema_sql', 'reference_sql'],
];

/// A drill that someone made up, with its solution.
final class DrillSpec {
  /// Throws a [SpecError] for a field that no drill can have.
  DrillSpec({
    required this.kind,
    required this.topic,
    required this.title,
    required this.task,
    required this.schemaSql,
    required this.referenceSql,
    this.expectError = false,
  }) {
    for (final name in _texts) {
      if (pythonStrip(_fields[name]! as String).isEmpty) throw _noText(name);
    }
    if (!kinds.contains(kind)) throw _notIn('kind', kinds);
    if (!topics.contains(topic)) throw _notIn('topic', topics);
    if (expectError && kind != 'predict') {
      throw const SpecError('expect_error only applies to a predict drill');
    }
  }

  /// Reads the fields of a JSON object.
  factory DrillSpec.fromJson(Map<String, Object?> raw) {
    final missing = [
      for (final name in ['kind', 'topic', ..._texts])
        if (!raw.containsKey(name)) name,
    ];
    if (missing.isNotEmpty) {
      throw SpecError('missing field: ${missing.join(', ')}');
    }
    String text(String name) => switch (raw[name]) {
      final String value => value,
      _ => throw _noText(name),
    };
    final texts = {for (final name in _texts) name: text(name)};
    final (kind, topic) = (raw['kind'], raw['topic']);
    final expectError = raw['expect_error'] ?? false;
    if (expectError is! bool) {
      throw const SpecError('expect_error must be true or false');
    }
    return DrillSpec(
      kind: kind is String ? kind : '',
      topic: topic is String ? topic : '',
      title: texts['title']!,
      task: texts['task_md']!,
      schemaSql: texts['schema_sql']!,
      referenceSql: texts['reference_sql']!,
      expectError: expectError,
    );
  }

  /// One of [kinds].
  final String kind;

  /// One of [topics].
  final String topic;

  /// The heading of the task.
  final String title;

  /// The task as markdown.
  final String task;

  /// Makes and fills the tables.
  final String schemaSql;

  /// The solution, or the query to predict.
  final String referenceSql;

  /// Whether the query to predict must fail.
  final bool expectError;

  Map<String, Object?> get _fields => {
    'kind': kind,
    'topic': topic,
    'title': title,
    'task_md': task,
    'schema_sql': schemaSql,
    'reference_sql': referenceSql,
    'expect_error': expectError,
  };

  /// The name of the drill: the same fields always give the same one.
  String get id {
    final text = pythonJsonEncode(_fields, sortKeys: true);
    return 'g-$topic-${sha256.convert(ascii.encode(text))}'.substring(
      0,
      'g-$topic-'.length + 8,
    );
  }
}

SpecError _noText(String name) => SpecError('$name must be a non-empty string');

SpecError _notIn(String name, List<String> known) =>
    SpecError('$name must be one of (${known.map(pythonReprOf).join(', ')})');

typedef _Reference = ({Executed done, Map<String, Grid> tables});

Future<_Reference> _runReference(MysqlEngine engine, DrillSpec spec) =>
    engine.sandbox(spec.schemaSql, (box) async {
      final done = await box.execute(spec.referenceSql);
      return (done: done, tables: await box.tables());
    });

/// Runs the solution twice: it must do what the spec says, and both times the
/// same.
Future<_Reference> _checked(MysqlEngine engine, DrillSpec spec) async {
  final first = await _runReference(engine, spec);
  final done = first.done;
  if (!done.ok && !spec.expectError) {
    throw SpecError('reference SQL failed: ${done.error}');
  }
  if (done.ok && spec.expectError) {
    throw const SpecError('reference SQL did not fail but expect_error is set');
  }
  if (!done.ok && done.code == null) {
    throw SpecError('no MySQL error code in: ${done.error}');
  }
  if (done.ok && done.rows.isEmpty) {
    throw const SpecError('reference output is empty');
  }
  final again = (await _runReference(engine, spec)).done;
  if (again.code != done.code ||
      pythonJsonEncode(again.rows) != pythonJsonEncode(done.rows)) {
    throw const SpecError('reference output is not deterministic');
  }
  return first;
}

/// Checks [spec] with MySQL, saves it in [folder] without its solution and
/// gives the id of the drill.
Future<String> saveSpec(
  MysqlEngine engine,
  String folder,
  DrillSpec spec,
) async {
  final reference = await _checked(engine, spec);
  if (FileSystemEntity.typeSync('$folder/${spec.id}') ==
      FileSystemEntityType.notFound) {
    _write(folder, spec, reference);
  }
  return spec.id;
}

void _write(String folder, DrillSpec spec, _Reference reference) {
  final done = reference.done;
  final predict = spec.kind == 'predict';
  final task = '# ${spec.title}\n\n${pythonStrip(spec.task)}\n';
  final files = {
    'meta.json': pythonJsonEncode({
      'kind': spec.kind,
      'topic': spec.topic,
      if (!done.ok) ...{'error_code': done.code, 'error_message': done.error},
    }),
    'DOCS-task.md': predict ? '$task\n$_howToPredict\n' : task,
    'schema.sql': '${pythonStrip(spec.schemaSql)}\n',
    'expected.txt': done.ok ? printedRows(done.rows) : 'ERROR ${done.code}\n',
    'tables.json': tablesJson(reference.tables),
    if (predict) 'query.sql': '${pythonStrip(spec.referenceSql)}\n',
  };
  final draft = Directory('$folder/.tmp-${spec.id}')
    ..createSync(recursive: true);
  for (final MapEntry(key: name, value: text) in files.entries) {
    File('${draft.path}/$name').writeAsStringSync(text);
  }
  draft.renameSync('$folder/${spec.id}');
}

/// Rows as `expected.txt` has them.
String printedRows(Rows rows) =>
    rows.map((row) => '${row.join('\t')}\n').join();

/// Tables as `tables.json` has them.
String tablesJson(Map<String, Grid> tables, {int? indent}) => pythonJsonEncode({
  for (final MapEntry(:key, :value) in tables.entries)
    key: {'columns': value.columns, 'rows': value.rows},
}, indent: indent);
