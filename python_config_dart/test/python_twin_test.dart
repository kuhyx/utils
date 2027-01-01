/// Reads the same files with the Python parsers, for as long as they are used.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_config/python_config.dart';
import 'package:test/test.dart';

const String _driver = '''
import json, sys, tomllib, yaml, datetime
def flat(v):
    if isinstance(v, dict): return {'d': [[flat(k), flat(x)] for k, x in v.items()]}
    if isinstance(v, list): return [flat(x) for x in v]
    return type(v).__name__[:1] + ':' + str(v)
def read(load, text):
    try: return flat(load(text))
    except Exception: return 'refused'
toml, yam = json.load(sys.stdin)
json.dump([[read(tomllib.loads, t) for t in toml], [read(yaml.safe_load, t) for t in yam]], sys.stdout)
''';

Object? _flat(Object? value) {
  if (value is Map) {
    return {
      'd': [
        for (final e in value.entries) [_flat(e.key), _flat(e.value)],
      ],
    };
  }
  if (value is List) return value.map(_flat).toList();
  final type = switch (value) {
    null => 'N',
    bool() => 'b',
    int() || BigInt() => 'i',
    double() => 'f',
    PythonMoment(:final day, :final text) =>
      day != null || text.contains('-') && text.length > 14 ? 'd' : 't',
    _ => 's',
  };
  return '$type:${pythonTextOf(value)}';
}

Object? _read(Object? Function(String) load, String text) {
  try {
    return _flat(load(text));
  } on FormatException {
    return 'refused';
  }
}

const List<String> _tomlValues = [
  '1', '-07', '0x_f', '0xF_f', '0b11', '0o17', '1_000', '1.5', '1e5', '1.', //
  '+inf', '-nan', 'true', 'tru', '"a"', r'"\x41\u00e9\e"', r'"\q"', r"'l\'",
  '"""\na "b" \\\n  c""""', "'''\nx'y''''", '[1, "a", ]', '[1 # c\n, 2]', '[,]',
  '{a = 1, b.c = 2}', '{a = 1, a.b = 2}', '{}', '{a.b = 1, a.c = [1],}',
  '2026-01-02', '2026-02-30', '2026-01-02T03:04:05.1234567Z', '03:04',
  '2026-01-02 03:04-01:30', '99999999999999999999', '1.10 # c', '', 'x',
];
const List<String> _keys = ['a', 'b', 'a.b', 'a.b.c', '"q k"', "'l'", '1', ''];

const List<String> _yamlValues = [
  '1', '010', '0x1F', '0b1_0', '1_0', '1:30', '1.10', '1e5', '1.5e+3', '.5', //
  '.inf', '-.INF', '.nan', 'yes', 'Off', 'on', 'true', 'TRUE', 'y', '~', 'null',
  '', '2026-01-02', '2026-1-2', '2026-01-02 3:04:05.12 -1:30',
  '2026-01-02T03:04:05Z', '2026-02-30', '"1.0"', "'yes'", 'a b', '^1.2.3',
  '>=1.0.0 <2.0.0', '[1.0, no, a]', '{a: 1.20, b: [x]}', '0o7', '+5', '!!str 5',
  '&x 7',
  '1.0 # c',
  '>-\n      a\n      b',
  '|\n      a\n',
  '*x',
  '08',
  'a\n      1',
];

const List<String> _twice = [
  'a', '"a"', 'on', '10', '010', 'ż 😀', "'on'", '8', //
];

bool _anchorTwice(String text) =>
    '&x '.allMatches(text).length > 1 || '&m '.allMatches(text).length > 1;

void main() {
  test('random TOML and YAML read as in Python', () async {
    final random = Random(int.parse(Platform.environment['SEED'] ?? '1'));
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    String toml() => [
      for (var i = random.nextInt(6); i >= 0; i--)
        switch (random.nextInt(6)) {
          0 => '[${pick(_keys)}]',
          1 => '[[${pick(_keys)}]]',
          2 => pick(['# note', '', '\t', '#\x01', '\r']),
          _ => '${pick(_keys)} = ${pick(_tomlValues)}',
        },
    ].join(pick(['\n', '\n', '\n', '\r\n']));
    String yaml() => [
      for (var i = random.nextInt(4); i >= 0; i--)
        random.nextInt(3) == 0
            ? 'k$i:\n    v: ${pick(_yamlValues)}\n    w: ${pick(_yamlValues)}'
            : pick([
                'k$i: ${pick(_yamlValues)}',
                'k$i:\n  - ${pick(_yamlValues)}', //
                'm$i: &m {a: 1}\nn$i:\n    <<: *m\n    b: 2',
                '${pick(['1', 'on', 'x'])}$i: 1',
                // Keys that come twice: the last value wins.
                '${pick(_twice)}: ${pick(_yamlValues)}',
                '${pick(_twice)}:\n  ${pick(_twice)}: 1\n  ${pick(_twice)}: 2',
                'f$i: {${pick(_twice)}: 1, ${pick(_twice)}: 2, a: 😀, a: 3}',
              ]),
    ].join('\n');
    final files = [
      [
        ..._tomlValues.map((v) => 'k = $v'),
        for (var i = 0; i < 20000; i++) toml(),
      ],
      [
        ..._yamlValues.map((v) => 'k: $v'),
        // PyYAML refuses an anchor given twice, package:yaml takes the last.
        for (var i = 0; i < 15000; i++)
          if (yaml() case final text when !_anchorTwice(text)) text,
      ],
    ];
    final process = await Process.start('python3', ['-c', _driver]);
    final out = process.stdout.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode(files));
    await process.stdin.close();
    final theirs = jsonDecode(await out) as List;
    for (final (kind, load) in [pythonTomlDecode, pythonYamlDecode].indexed) {
      final wrong = <String>[];
      for (final (i, text) in files[kind].indexed) {
        final (mine, their) = (_read(load, text), (theirs[kind] as List)[i]);
        if (jsonEncode(mine) != jsonEncode(their)) {
          wrong.add('${jsonEncode(text)}\n   dart $mine\n python $their');
        }
      }
      wrong.sort((a, b) => a.length - b.length);
      expect(wrong.length, 0, reason: wrong.take(6).join('\n'));
    }
  });
}
