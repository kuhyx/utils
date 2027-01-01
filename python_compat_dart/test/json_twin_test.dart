/// Compares every answer with the real `json`, `hmac` and `hashlib` of Python.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const String driver = r'''
import hashlib, hmac, json, re, sys
for line in sys.stdin:
    text = json.loads(line)
    try:
        v = json.loads(text)
    except ValueError:
        print(json.dumps(None))
        continue
    canon = json.dumps(v, sort_keys=True, separators=(",", ":"))
    print(json.dumps([
        json.dumps(v), canon, json.dumps(v, indent=2),
        json.dumps(v, indent=1, sort_keys=True),
        # Half a pair cannot be saved as UTF-8, so Dart writes it as an escape.
        re.sub("[\ud800-\udfff]", lambda m: f"\\u{ord(m[0]):04x}",
               json.dumps(v, indent=1, ensure_ascii=False)),
        hmac.new(b"k\x00y", canon.encode(), hashlib.sha256).hexdigest(),
    ]))
''';

List<Object?>? runDart(String text) {
  final Object? value;
  try {
    value = pythonJsonDecode(text);
  } on FormatException {
    return null;
  }
  return [
    pythonJsonEncode(value),
    pythonJsonEncode(value, sortKeys: true, compact: true),
    pythonJsonEncode(value, indent: 2),
    pythonJsonEncode(value, indent: 1, sortKeys: true),
    pythonJsonEncode(value, indent: 1, ascii: false),
    if (value is Map<String, Object?>)
      rowSignature(value, utf8.encode('k\x00y')),
  ];
}

const hard = [
  '',
  ' ',
  '{}',
  '[]',
  ' [ ] ',
  '{"a":1,"a":2}',
  '{"b":1,"a":{"d":[],"c":{}}}',
  '[1,]',
  '{"a":1,}',
  '{a:1}',
  "{'a':1}",
  '[1 2]',
  '1 2',
  'nul',
  'nulls',
  'True',
  'NaN',
  '-NaN',
  '[Infinity,-Infinity]',
  '01',
  '-',
  '-0',
  '-0.0',
  '+1',
  '.5',
  '5.',
  '1e5',
  '1E+5',
  '1e',
  '1e400',
  '-1e400',
  '1e-400',
  '5e-324',
  '1.7976931348623157e308',
  '9007199254740993',
  '9223372036854775807',
  '9223372036854775808',
  '-9223372036854775809',
  '0.30000000000000004',
  '100000000000000000000.0',
  r'"\ud83d\ude42 \ud83d x \ude42"',
  r'"\u007f\u0080\u2028\/\b\f\n\r\t\u0001"',
  r'"\x41"',
  r'"\u12"',
  '"a\tb"',
  '"a\nb"',
  '"open',
  '"\x7f ż 🙂"',
  '\u00a0[]',
  '\ufeff[]',
  '[[[[[[1]]]]]]',
  '{"\uffee":1,"🙂":2,"z":3,"Z":4,"":5}',
];

void main() {
  test('Python gives the same values, texts and signatures', () async {
    final random = Random(656);
    double anyDouble() {
      while (true) {
        final data = ByteData(8)
          ..setUint32(0, random.nextInt(1 << 32))
          ..setUint32(4, random.nextInt(1 << 32));
        final value = data.getFloat64(0);
        if (value.isFinite) return value;
      }
    }

    String anyText() => String.fromCharCodes([
      for (var i = random.nextInt(8); i > 0; i--)
        if (random.nextBool())
          32 + random.nextInt(96)
        else
          [0, 9, 0x17c, 0x2028, 0xffee, 0x1f642][random.nextInt(6)],
    ]);
    Object? anyValue(int depth) => switch (random.nextInt(depth > 3 ? 6 : 8)) {
      0 => null,
      1 => random.nextBool(),
      2 => random.nextInt(1 << 32) - (1 << 31),
      3 => anyDouble(),
      4 => random.nextInt(1000000) / 1000,
      5 => anyText(),
      6 => [for (var i = random.nextInt(4); i > 0; i--) anyValue(depth + 1)],
      _ => <String, Object?>{
        for (var i = random.nextInt(5); i > 0; i--)
          anyText(): anyValue(depth + 1),
      },
    };

    final texts = [
      ...hard,
      for (var i = 0; i < 3000; i++) jsonEncode(anyValue(0)),
      for (var i = 0; i < 2000; i++) '${anyDouble()}',
      for (var i = 0; i < 1000; i++) jsonEncode({'hmacs': anyValue(1)}),
    ];
    final process = await Process.start('python3', ['-c', driver]);
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map((line) => jsonDecode(line) as List<Object?>?)
        .toList();
    texts.map(jsonEncode).forEach(process.stdin.writeln);
    await process.stdin.close();
    final python = await answers;
    expect(await process.exitCode, 0, reason: await errors);
    expect(python, hasLength(texts.length));
    for (final (index, text) in texts.indexed) {
      final dart = runDart(text);
      expect(
        dart,
        python[index]?.sublist(0, dart?.length ?? 5),
        reason: jsonEncode(text),
      );
    }
  });
}
