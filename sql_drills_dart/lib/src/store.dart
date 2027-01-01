import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/fixtures.g.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/normalize.dart';

const int _previewRows = 5;

/// A drill as its files: `meta.json`, `DOCS-task.md`, `schema.sql`,
/// `expected.txt`, `tables.json`, and `query.sql` of a prediction.
final class StoredDrill {
  /// A drill whose files [read] gives; null is a file that is not there.
  factory StoredDrill(
    String id,
    String source,
    String? Function(String name) read,
  ) {
    String text(String name) =>
        read(name) ?? (throw BrokenDrillError('drill $id: cannot read $name'));
    final info = _object(id, 'meta.json', text('meta.json'));
    final lines = pythonSplitLines(text('DOCS-task.md'));
    final (topic, kind) = (info['topic'], info['kind']);
    final (code, error) = (info['error_code'], info['error_message']);
    if (lines.isEmpty || topic is! String || kind is! String) {
      throw BrokenDrillError('drill $id: no title, topic or kind');
    }
    return StoredDrill._(
      DrillMeta(
        id: id,
        title: lines.first.replaceFirst(RegExp('^[# ]+'), ''),
        topic: topic,
        kind: kind,
        source: source,
      ),
      code is int ? code : null,
      error is String ? error : null,
      text,
    );
  }

  const StoredDrill._(this.meta, this.errorCode, this.error, this.text);

  /// What a list shows of it.
  final DrillMeta meta;

  /// The error that the query of this drill gives, if that is its answer.
  final int? errorCode;

  /// The words of MySQL for that error.
  final String? error;

  /// A file of the drill.
  final String Function(String name) text;

  /// The rows that the right query prints.
  Rows get expectedRows => parseRows(text('expected.txt'));

  /// What a person may see of it.
  Drill get shown {
    final predict = meta.kind == 'predict';
    final tables = _object(meta.id, 'tables.json', text('tables.json'));
    return Drill(
      meta: meta,
      task: text('DOCS-task.md'),
      schemaSql: text('schema.sql'),
      tables: {
        for (final MapEntry(:key, :value) in tables.entries)
          key: _grid(meta.id, value),
      },
      expectedPreview: predict
          ? const []
          : expectedRows.take(_previewRows).toList(),
      query: predict ? pythonStrip(text('query.sql')) : null,
    );
  }
}

Map<String, Object?> _object(String id, String name, String text) {
  try {
    final value = pythonJsonDecode(text);
    if (value is Map<String, Object?>) return value;
  } on FormatException {
    // The message below says which file it is.
  }
  throw BrokenDrillError('drill $id: $name is not a JSON object');
}

Grid _grid(String id, Object? value) {
  if (value case {
    'columns': final List<Object?> columns,
    'rows': final List<Object?> rows,
  } when rows.every((row) => row is List<Object?>)) {
    return Grid(
      [for (final cell in columns) '$cell'],
      [
        for (final row in rows.cast<List<Object?>>())
          [for (final cell in row) '$cell'],
      ],
    );
  }
  throw BrokenDrillError('drill $id: tables.json has no columns and rows');
}

/// The drills that come with this package, in order.
final List<StoredDrill> builtinDrills = [
  for (final MapEntry(key: id, value: files) in fixtures.entries)
    StoredDrill(id, 'builtin', (name) => files[name]),
];

/// The drills in [folder], in order; none if there is no such folder.
List<StoredDrill> drillsIn(String folder) {
  final root = Directory(folder);
  if (!root.existsSync()) return [];
  final names = [
    for (final entry in root.listSync())
      if (File('${entry.path}/meta.json').existsSync())
        entry.path.substring(entry.parent.path.length + 1),
  ]..sort(compareByCodePoint);
  return [
    for (final id in names)
      StoredDrill(
        id,
        'generated',
        (name) => pythonReadText('$folder/$id/$name'),
      ),
  ];
}

/// The drill called [key]; `03` is short for the built-in `03_month_bucket`.
StoredDrill findDrill(List<StoredDrill> drills, String key) {
  for (final drill in drills) {
    if (drill.meta.id == key) return drill;
  }
  for (final drill in drills) {
    final builtin = drill.meta.source == 'builtin';
    if (builtin && drill.meta.id.split('_').first == key) return drill;
  }
  throw UnknownDrillError('unknown drill: $key');
}
