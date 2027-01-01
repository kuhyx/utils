import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/dialect.dart';
import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/statement_text.dart';

final RegExp _tableDef = pythonRegExp(r'Table:\s*(\w+)', ignoreCase: true);
final RegExp _inputName = pythonRegExp(
  r'(\w+) table:?',
  full: true,
  ignoreCase: true,
);
final RegExp _example = pythonRegExp(r'Example\s*\d+', ignoreCase: true);
final RegExp _fenced = pythonRegExp(
  r'```.*?```|<pre\b.*?</pre>',
  dotAll: true,
  ignoreCase: true,
);
final RegExp _order = pythonRegExp(
  r'\border(?:ed)?\s+by\b|\bsorted\b|\b(?:ascending|descending)\s+order\b',
  ignoreCase: true,
);
final RegExp _int = RegExp(r'^[+-]?[0-9]+$');
final RegExp _decimal = RegExp(r'^[+-]?[0-9]+\.[0-9]+$');
final RegExp _date = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
final RegExp _datetime = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$',
);
final BigInt _intMax = BigInt.from(0x7fffffff);

/// A column of a statement and the word for its type.
typedef DeclaredColumn = ({String name, String type});

/// One example of a statement: the tables that go in, the rows that come out.
final class Example {
  /// An example with its tables.
  const Example(this.inputs, this.expected);

  /// The tables that go in, by name.
  final Map<String, Grid> inputs;

  /// The rows that must come out.
  final Grid expected;
}

/// A LeetCode statement as something that can be run.
final class Problem {
  /// A problem from its parts.
  const Problem({
    required this.schemas,
    required this.examples,
    required this.ordered,
  });

  /// Reads a fetched statement, markdown or HTML, or throws a
  /// [NoExamplesError].
  factory Problem.parse(String statement) {
    final lines = pythonSplitLines(plainStatement(statement));
    final tables = {for (final one in findTables(lines)) one.start: one};
    final walk = _Walk();
    for (var at = 0; at < lines.length;) {
      final table = tables[at];
      if (table == null) {
        walk.line(pythonStrip(lines[at++]));
      } else {
        walk.table(table.grid);
        at = table.end;
      }
    }
    walk.flush();
    if (walk.examples.isEmpty) {
      throw const NoExamplesError(
        'no examples with Input and Output tables found in the statement',
      );
    }
    return Problem(
      schemas: walk.schemas,
      examples: walk.examples,
      ordered: asksForOrder(statement),
    );
  }

  /// The columns that the statement declares, by table.
  final Map<String, List<DeclaredColumn>> schemas;

  /// The examples, in the order of the statement.
  final List<Example> examples;

  /// Whether the order of the rows counts.
  final bool ordered;

  /// Makes and fills every input table of [example].
  String schemaSql(Example example, Dialect dialect) => [
    for (final MapEntry(key: name, value: grid) in example.inputs.entries)
      _tableSql(name, grid, dialect),
  ].join('\n');

  String _tableSql(String name, Grid grid, Dialect dialect) {
    final declared = _declared(name);
    final names = grid.columns.map(dialect.quoteName).toList();
    final columns = [
      for (final (at, column) in grid.columns.indexed)
        '${names[at]} ${dialect.typeOf(_typeOf(declared, column, grid, at))}',
    ];
    final table = dialect.quoteName(name);
    final make = 'CREATE TABLE $table (${columns.join(', ')});';
    if (grid.rows.isEmpty) return make;
    final rows = [
      for (final row in grid.rows) '(${row.map(dialect.literal).join(', ')})',
    ];
    return '$make\nINSERT INTO $table (${names.join(', ')}) '
        'VALUES ${rows.join(', ')};';
  }

  Map<String, String> _declared(String name) {
    for (final MapEntry(key: known, value: columns) in schemas.entries) {
      if (known.toLowerCase() != name.toLowerCase()) continue;
      return {for (final one in columns) one.name.toLowerCase(): one.type};
    }
    return const {};
  }
}

String _typeOf(Map<String, String> declared, String column, Grid grid, int at) {
  final type = declared[column.toLowerCase()] ?? '';
  return type.isNotEmpty ? type : _guess(grid.rows.map((row) => row[at]));
}

/// The type that fits all [values] when the statement names none.
String _guess(Iterable<String> values) {
  final cells = values.where((cell) => cell.toLowerCase() != 'null').toList();
  if (cells.isEmpty) return 'varchar';
  if (cells.every(_int.hasMatch)) {
    return cells.any((cell) => BigInt.parse(cell).abs() > _intMax)
        ? 'bigint'
        : 'int';
  }
  if (cells.every((cell) => _int.hasMatch(cell) || _decimal.hasMatch(cell))) {
    return 'decimal';
  }
  if (cells.every(_date.hasMatch)) return 'date';
  return cells.every(_datetime.hasMatch) ? 'datetime' : 'varchar';
}

/// Whether the prose before Example 1 asks for an order of the rows.
bool asksForOrder(String statement) {
  final prose = statement.split(_example).first;
  return _order.hasMatch(prose.replaceAll(_fenced, ''));
}

enum _Section { input, output }

/// The state while going through the lines of a statement.
class _Walk {
  final Map<String, List<DeclaredColumn>> schemas = {};
  final List<Example> examples = [];
  Map<String, Grid> _inputs = {};
  Grid? _expected;
  _Section? _section;
  String? _schemaName;
  String? _inputNamed;

  void flush() {
    final expected = _expected;
    if (_inputs.isNotEmpty && expected != null) {
      examples.add(Example(_inputs, expected));
    }
    _inputs = {};
    _expected = null;
    _section = null;
  }

  void line(String text) {
    if (_example.matchAsPrefix(text) != null) {
      flush();
    } else if (text.startsWith('Input:')) {
      if (_expected != null) flush();
      _section = _Section.input;
    } else if (text.startsWith('Output:')) {
      _section = _Section.output;
    } else if (_tableDef.matchAsPrefix(text) case final found?) {
      _schemaName = found[1];
    } else if (_inputName.firstMatch(text) case final found?) {
      _inputNamed = found[1];
    }
  }

  void table(Grid grid) {
    final head = grid.columns.map((cell) => cell.toLowerCase()).toList();
    if (head.length == 2 && head[0] == 'column name' && head[1] == 'type') {
      final name = _schemaName;
      if (name == null) return;
      schemas[name] = [
        for (final row in grid.rows) (name: row[0], type: row[1]),
      ];
    } else if (_section == _Section.input) {
      final name =
          _inputNamed ?? (schemas.length == 1 ? schemas.keys.first : null);
      if (name != null) _inputs[name] = grid;
      _inputNamed = null;
    } else if (_section == _Section.output) {
      _expected ??= grid;
    }
  }
}
