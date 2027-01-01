// Long joined texts read better in one list entry than in helpers.
// ignore_for_file: no_adjacent_strings_in_list
/// Gives the live Python generator the same sources, as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import '../tool/generate.dart' as generate;
import '../tool/src/emit.dart' as emit;

const _words = [
  'kuhy',
  "it's",
  'a "b"',
  'zażółć',
  '😀',
  'x@y',
  '',
  r'c\d',
  '  ',
];

/// Seeded sources; about one in four has a fault that both must refuse.
void _writeSources(Directory root, Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  String colour() =>
      '#${random.nextInt(1 << 24).toRadixString(16).padLeft(6, '0')}';
  String coordinate(int from) => switch (random.nextInt(6)) {
    0 => '$from',
    1 => '$from.',
    2 => '$from.${random.nextInt(1000000)}',
    3 => '$from.0000${random.nextInt(100)}',
    4 => '$from.50',
    _ => '${from + 0.25}',
  };
  String subpath(int column) {
    final x = column * 1000 - 2000;
    final points = [
      for (var i = 0; i < 3 + random.nextInt(9); i++)
        '${coordinate(x + random.nextInt(900))}'
            '${pick([' ', ',', ', '])}${coordinate(random.nextInt(900000))}',
    ];
    return 'M${points.join(pick([' L', 'L', ' ']))}${pick(['Z', ' Z '])}';
  }

  var column = 0;
  final paths = [
    for (var i = 0; i < 1 + random.nextInt(3); i++)
      '<path fill="${pick([colour(), '#ECEAE9'])}" d="'
          '${[for (var j = 0; j < 1 + random.nextInt(2); j++) subpath(column++)].join()}"/>',
  ];
  final fault = random.nextInt(24);
  if (fault == 0) paths.add('<path fill="#000000" d="M1 1C5 1 5 5 1 1Z"/>');
  if (fault == 1) paths.add('<g transform="scale(2)"/>');
  if (fault == 2) paths.add('<path fill="#000000" d="M1 1L2 2"/>');
  if (fault == 3) paths.add(paths.first);
  final space = pick(['', ' xmlns="http://www.w3.org/2000/svg"']);
  final field = fault == 4 ? 'other' : 'field';
  final svg =
      '<svg$space viewBox="0 0 ${pick(['512', '64.0', '10.9'])} 10">\n'
      '<!-- ${pick(_words)} -->\n'
      '<rect id="$field" fill="${colour()}"/>${paths.join('\n')}</svg>\n';
  String table(List<String> names) => [
    for (final name in names) '  $name: ${colour()}; /* a; b: c */\n',
  ].join();
  final sizes = [
    for (final name in ['--radius-md', '--space-2', '--space-3', '--text-body'])
      if (fault != 5 || name != '--space-3')
        '  $name: ${random.nextInt(40)}${pick(['px', ''])};\n',
  ].join();
  const colours = [
    ...['--bg', '--surface-1', '--border', '--text', '--focus-ring'],
  ];
  final css =
      ':root {\n${table(colours)}$sizes}\n'
      '@media (prefers-color-scheme: light) {\n  :root {\n'
      '${table(colours.sublist(random.nextInt(4)))}  }\n}\n';
  void put(String path, String text) => File('${root.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      random.nextInt(8) == 0 ? text.replaceAll('\n', '\r\n') : text,
    );
  put('logo.svg', svg);
  put('tokens.css', css);
  put(
    'credit/credit.json',
    pythonJsonEncode({
      'url': 'https://${pick(['kuhy.duckdns.org', 'a.b/c?d=e', 'x.y/~z'])}',
      'text': [for (var i = 0; i < 3; i++) pick(_words)].join(' '),
      'logo': 'logo.svg',
      'tokens': 'tokens.css',
    }),
  );
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('credit_twin'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('600 random sources give the same files, or a refusal', () async {
    final dirs = [
      for (var seed = 0; seed < 600; seed++)
        Directory('${temp.path}/$seed')..createSync(),
    ];
    for (final (seed, dir) in dirs.indexed) {
      _writeSources(dir, Random(seed));
    }
    final python = await Process.start('python3', ['test/twin_driver.py']);
    final errors = python.stderr.transform(utf8.decoder).join();
    final lines = python.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    for (final dir in dirs) {
      python.stdin.writeln(jsonEncode('${dir.path}/credit'));
    }
    await python.stdin.close();
    final answers = await lines;
    expect(await python.exitCode, 0, reason: await errors);
    expect(answers, hasLength(dirs.length));
    var refused = 0;
    for (final (seed, dir) in dirs.indexed) {
      Map<String, String>? ours;
      try {
        ours = generate.render('${dir.path}/credit');
      } on FormatException {
        refused++;
      }
      final theirs = jsonDecode(answers[seed]) as Map<String, Object?>?;
      expect(ours?.keys, theirs?.keys, reason: 'seed $seed');
      for (final stack in ours?.keys ?? const <String>[]) {
        expect(ours![stack], theirs![stack], reason: 'seed $seed, $stack');
      }
    }
    expect(refused, inInclusiveRange(60, 540));
  });

  test('numbers read as Python %g writes them', () async {
    final random = Random(7);
    final values = [
      0.0001, 0.00001234, 123456.7, 999999.5, 1234567.5, 0.5, -0.5, 1e-7, //
      99999.95, 48398.25, 48398.75, 0.5000005, 1.000005, 12, -3, 1e20,
      for (var i = 0; i < 3000; i++)
        (random.nextDouble() - .5) * pow(10, random.nextInt(24) - 10),
      for (var i = 0; i < 3000; i++)
        random.nextInt(1 << 30) / (1 << random.nextInt(24)),
    ].map((v) => v.toDouble()).toList();
    final result = await Process.run('python3', [
      '-c',
      'import json,sys\nfor v in json.loads(sys.argv[1]): '
          'v=float(v); print(f"{v:g}" if v != int(v) else f"{int(v)}.0")',
      jsonEncode(values),
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final expected = (result.stdout as String).trim().split('\n');
    expect(values.map(emit.number).toList(), expected);
  });
}
