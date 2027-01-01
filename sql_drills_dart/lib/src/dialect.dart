import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/errors.dart';

const Map<String, String> _types = {
  'int': 'INT',
  'integer': 'INT',
  'bigint': 'BIGINT',
  'date': 'DATE',
  'decimal': 'DECIMAL(20,6)',
  'text': 'TEXT',
};

final RegExp _word = pythonRegExp(r'\w+');
final RegExp _datetime = pythonRegExp(r'\bDATETIME\b', ignoreCase: true);

/// The two databases, and how each writes names, types and values.
enum Dialect {
  /// MySQL 8.
  mysql({'datetime': 'DATETIME', 'float': 'DOUBLE', 'double': 'DOUBLE'}),

  /// PostgreSQL 18.
  postgresql({
    'datetime': 'TIMESTAMP',
    'float': 'DOUBLE PRECISION',
    'double': 'DOUBLE PRECISION',
  });

  const Dialect(this._own);

  /// The dialect of that name, or a [DialectError].
  factory Dialect.of(String name) =>
      values.asNameMap()[name] ??
      (throw DialectError(
        'unknown dialect ${pythonReprOf(name)}; '
        'use one of ${values.map((one) => one.name).join(', ')}',
      ));

  final Map<String, String> _own;

  /// A quoted name; PostgreSQL gets it in lower case, as a query without
  /// quotes asks for it.
  String quoteName(String name) => switch (this) {
    mysql => '`${name.replaceAll('`', '``')}`',
    postgresql => '"${name.toLowerCase().replaceAll('"', '""')}"',
  };

  /// The type of a column from the word in a statement.
  String typeOf(String declared) {
    final word = _word.matchAsPrefix(pythonStrip(declared))?[0]?.toLowerCase();
    return _own[word] ?? _types[word] ?? 'VARCHAR(255)';
  }

  /// A cell of a statement as a value in SQL.
  String literal(String value) {
    if (value.toLowerCase() == 'null') return 'NULL';
    final body = value.replaceAll("'", "''");
    return "'${this == mysql ? body.replaceAll(r'\', r'\\') : body}'";
  }
}

/// The schema of a drill, written for MySQL, in words that PostgreSQL knows.
String toPostgres(String schemaSql) =>
    schemaSql.replaceAll('`', '"').replaceAll(_datetime, 'TIMESTAMP');
