import 'dart:io';
import 'dart:math';

import 'package:sql_drills/sql_drills.dart';

/// What the fake docker answers, by the kind of question.
typedef Plan = Map<String, ({int code, String out, String err})>;

/// One user with a fake docker. Its PATH has no other program: a fake that does
/// not start would let the real docker take its place.
class World {
  World(Plan plan) : folder = Directory.systemTemp.createTempSync('drills') {
    Directory('${folder.path}/bin').createSync();
    Directory('${folder.path}/config').createSync();
    File(
      '${folder.path}/config/root_password',
    ).writeAsStringSync('secret of root\n');
    Link('${folder.path}/bin/cat').createSync('/usr/bin/cat');
    final docker = File('${folder.path}/bin/docker')
      ..writeAsStringSync(_docker);
    Process.runSync('chmod', ['+x', docker.path]);
    for (final MapEntry(key: name, value: said) in plan.entries) {
      File('${folder.path}/$name.out').writeAsStringSync(said.out);
      File('${folder.path}/$name.err').writeAsStringSync(said.err);
      File('${folder.path}/$name.code').writeAsStringSync('${said.code}');
    }
  }

  static const String _docker = r'''
#!/bin/bash
cd "$WORLD" || exit 9
text=
[[ "$*" == *" mysql "* ]] && text=$(cat)
all="$*$text"
case "$all" in
  inspect*) name=state ;;
  network*) name=network ;;
  *mysqladmin*|*pg_isready*) name=ready ;;
  "start "*|"run "*|"rm "*) name=$1 ;;
  *"SELECT 1;") name=login ;;
  *"ALTER USER"*) name=alter ;;
  *"CREATE DATABASE"*) name=provision ;;
  *"DROP DATABASE"*) name=drop ;;
  *information_schema*) name=columns ;;
  *"LIMIT 200;") name=table ;;
  *max_execution_time*) if [[ "$*" == *" -N "* ]]; then name=rows; else name=heads; fi ;;
  *" --csv "*" -t "*|*" mysql "*) name=load ;;
  *) name=csv ;;
esac
{ printf '<%s>' "$@"; printf '[%s][%s][%s]%s\n' "$text" "$MYSQL_PWD" "$MYSQL_ROOT_PASSWORD" "$name"; } >>log
if [[ -e again && $name == rows && -e rows2.out ]]; then name=rows2; fi
[[ $name == rows ]] && : >again
[[ -e $name.out ]] || exit 0
cat "$name.out"; cat "$name.err" >&2
exit "$(cat "$name.code")"
''';

  final Directory folder;

  Map<String, String> get home => {
    'HOME': folder.path,
    'WORLD': folder.path,
    'PATH': '${folder.path}/bin',
    'SQL_DRILLS_DATA': '${folder.path}/data',
    'SQL_DRILLS_CONFIG': '${folder.path}/config',
  };

  /// Every call of docker, without the random names of the databases.
  String get calls {
    final log = File('${folder.path}/log');
    if (!log.existsSync()) return '';
    return log.readAsStringSync().replaceAll(
      RegExp('(?<=drill_|u_)[0-9a-f]{8}'),
      'NAME',
    );
  }

  /// The files of the drills that were saved.
  Map<String, String> get saved {
    final data = Directory('${folder.path}/data');
    if (!data.existsSync()) return {};
    return {
      for (final file in data.listSync(recursive: true).whereType<File>())
        file.path.substring(data.path.length): file.readAsStringSync(),
    };
  }

  void remove() => folder.deleteSync(recursive: true);
}

/// Random questions that are close to real ones.
class Maker {
  Maker(this._random);

  final Random _random;

  static const List<String> _cells = [
    ...['NULL', 'null', '0', '-0', '0.50', '.5', '1e3', '12E-2', 't', 'f'],
    ...['true', 'False', '+7', '2147483648', '-2147483649', 'Zoë', '', ' '],
    ...['2026-01-02', '2026-01-02 03:04:05', "it's", r'a\b', 'x  ', '...'],
    ...['12345678901234567890123456785', '1234567890123456789012345678.5'],
    ...['99999999999999999999999999999.9', '1.0e-30', '0007', '𝄞', '\u00a0z'],
    ...['ERROR', 'a', 'b', '1', '2', '1.0', '2.00', 'a\u2028b', '"', '-3.25'],
  ];
  static const List<String> _names = [
    ...['id', 'Name', 'user_id', 'Employee', 'sales', 'Zoë', 'a`b', 'q"r'],
  ];
  static const List<String> _types = [
    ...['int', 'varchar', 'INTEGER(11)', 'date', 'datetime', 'float', ''],
    ...['decimal', 'enum', 'Double precision', 'text', ' bigint', '(x)'],
  ];
  static const List<String> _bits = [
    ...['&lt;', '&amp', '&nbsp;', '&#39;', '&#x80;', '&notit;', '&#xfffe;'],
    ...['&#0;', '&bogus;', '&#99999999999999999999;', '&copy', '&', '&#xd800'],
    ...['<p>', '</p>', '<pre class="a">', '</PRE>', '<br/>', '</strong>'],
    ...['<h2>', '<code>', '</code>', '<1>', '<a b', 'text', '**', '`', '\r\n'],
    ...['\n', ' ', '\u00a0', '&NotEqualTilde;', '&acE;', '&ampx', '\x1c'],
  ];
  static const List<String> _sqlBits = [
    ...['\n', '\r', ' ', r'\', r'\!', '\ufeff', 'SELECT 1', ';', '--', '\t'],
    ...['`a`', 'datetime', 'DATETIME', 'x_datetime', '\u2028', 'DateTime(6)'],
  ];
  static const List<String> _csvBits = [
    ...['"', '""', ',', '\n', 'a', r'\N', ' ', '\u2028', 'é', '"a,b"', '\n\n'],
  ];

  T _one<T>(List<T> from) => from[_random.nextInt(from.length)];
  bool _may(double chance) => _random.nextDouble() < chance;
  String _many(List<String> from, int most) => [
    for (var at = _random.nextInt(most + 1); at > 0; at--) _one(from),
  ].join();
  String get _dialect => _one(['mysql', 'postgresql']);

  Rows _rows([int? width]) => [
    for (var row = _random.nextInt(5); row > 0; row--)
      [for (var at = width ?? _random.nextInt(4); at > 0; at--) _one(_cells)],
  ];

  /// Two lists of rows that are often nearly the same.
  (Rows, Rows) _pair() {
    final rows = _rows(1 + _random.nextInt(3));
    if (_may(0.2)) return (rows, _rows());
    final other = [
      for (final row in rows)
        [
          for (final cell in row)
            if (_may(0.05)) _one(_cells) else cell,
        ],
    ];
    if (_may(0.3)) other.shuffle(_random);
    if (_may(0.1)) other.addAll(_rows());
    if (_may(0.1) && other.isNotEmpty) other.removeLast();
    return (rows, other);
  }

  Map<String, List<Object?> Function()> get calls => {
    'canon': () => [_one(_cells), _dialect],
    'results': () {
      final (one, two) = _pair();
      return [one, two, _dialect, _may(0.5), _may(0.3)];
    },
    'compare': () {
      final (one, two) = _pair();
      return [one, two];
    },
    'grid': () => [_rows()],
    'rows': () => [_printed(_rows())],
    'text': () => [_many(_bits, 12)],
    'unescape': () => [_many(_bits, 8)],
    'csv': () => [_many(_csvBits, 12)],
    'statement': () => [statement(), _dialect],
    'meta': () => [_many(_sqlBits, 6)],
    'postgres': () => [_many(_sqlBits, 6)],
    'literal': () => [_one(_cells), _dialect],
    'name': () => [_one(_names), _dialect],
    'type': () => [_one(_types), _dialect],
    'check': () => [
      _one(['mysql', 'postgresql', 'sqlite', "it's"]),
    ],
  };

  String _drawn(List<String> columns, Rows rows) {
    const rule = '+----+----+';
    String line(List<String> cells) => '| ${cells.join(' | ')} |';
    return [
      if (_may(0.9)) rule,
      line(columns),
      if (_may(0.9)) rule,
      for (final row in rows) line(row),
      if (_may(0.03)) '| ragged | one | two | three | four |',
      if (_may(0.9)) rule,
    ].join('\n');
  }

  String _table() {
    final columns = [
      for (var at = 1 + _random.nextInt(3); at > 0; at--)
        if (_may(0.1)) '...' else _one(_names.take(6).toList()),
    ];
    return _drawn(columns, _rows(columns.length));
  }

  /// A LeetCode statement, or nearly one.
  String statement() {
    final names = ['Employee', 'sales', 'Zoë']..shuffle(_random);
    final tables = names.take(1 + _random.nextInt(2)).toList();
    final text = [
      for (final name in tables) ...[
        if (_may(0.95)) 'Table: `$name`',
        '',
        _drawn(
          ['Column Name', 'Type'],
          [
            for (final column in _names.take(4)) [column, _one(_types)],
          ],
        ),
        'id is the primary key.',
      ],
      _one([
        ...['Return the result in any order.', 'Sort it, ordered by id.'],
        ...['Return it **sorted**.', 'Order  by `id` in ascending order.'],
      ]),
      for (var example = 1; example < 3; example++) ...[
        if (_may(0.9)) '**Example $example:**',
        '',
        '```',
        if (_may(0.95)) 'Input:',
        for (final name in tables) ...[if (_may(0.9)) '$name table:', _table()],
        if (_may(0.95)) 'Output:',
        _table(),
        'Explanation: order by nothing.',
        '```',
      ],
    ].join('\n');
    if (_may(0.5)) return text;
    final body = text.replaceAll('```', '').replaceAll('"', '&quot;');
    return '<p>$body</p>'.replaceAll('\n\n', '<br>\n');
  }

  String _printed(Rows rows) => rows.map((row) => '${row.join('\t')}\n').join();

  /// What docker says in one world: mostly what a healthy one does.
  Plan plan() {
    ({int code, String out, String err}) say(String out, [double bad = 0.05]) {
      if (!_may(bad)) return (code: 0, out: out, err: '');
      final code = _one(['ERROR 1064 (42000) at line 1: no', ' it broke ']);
      return (code: 1, out: '', err: '$code\n');
    }

    final width = 1 + _random.nextInt(3);
    final rows = _printed(_rows(width));
    final heads = [for (var at = width; at > 0; at--) _one(_names)];
    return {
      'state': say(_one(['running\n', 'exited\n']), 0.3),
      'network': say('[]', 0.3),
      'ready': say('', 0.1),
      for (final name in ['start', 'run', 'provision', 'load', 'alter'])
        name: say(''),
      'login': say('1\n', 0.3),
      'rows': say(rows, 0.2),
      if (_may(0.1)) 'rows2': say(_printed(_rows(width))),
      'heads': say('${heads.join('\t')}\n$rows', 0),
      'csv': say('${_csvLine(heads)}${_rows(width).map(_csvLine).join()}', 0.2),
      'columns': say('sales\tid\nsales\tName\nEmployee\tid\n'),
      'table': say(_printed(_rows(2))),
    };
  }

  String _csvLine(List<String> cells) =>
      '${cells.map((cell) => '"${cell.replaceAll('"', '""')}"').join(',')}\n';

  /// Calls that one user makes after each other.
  List<List<Object?>> words() {
    final sql = _may(0.1) ? r'\! id' : 'SELECT * FROM sales;';
    const spec = {
      'kind': 'write',
      'topic': 'pivot',
      'title': 'A pivot',
      'task_md': ' Do it.\n\n',
      'schema_sql': '\nCREATE TABLE sales (id INT);\n',
      'reference_sql': 'SELECT id FROM sales; ',
    };
    final odd = {
      ...spec,
      if (_may(0.5)) 'kind': 'predict',
      if (_may(0.4)) 'expect_error': _may(0.7),
      if (_may(0.1)) _one(spec.keys.toList()): _one<Object>(['', ' ', 3, 'é']),
    };
    if (_may(0.1)) odd.remove(_one(spec.keys.toList()));
    const keys = [
      ...['01_pivot_sum', '03', 't06_alias_in_where', 't07', 't01', 'nope'],
    ];
    return [
      ['start', _dialect],
      ['run', _one(keys), sql, _dialect],
      ['problem', statement(), sql, _dialect],
      if (_may(0.1))
        ['problem', 'https://leetcode.com/problems/two-sum/', sql, _dialect],
      [
        'check_prediction',
        _one(keys),
        if (_may(0.3))
          [
            ['', ' Error '],
            [''],
          ]
        else
          _rows(),
      ],
      ['save_generated', odd],
      ['list_drills'],
      ['get_drill', _one(keys)],
      ['stop', _dialect],
    ];
  }
}
