import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const String _python = '''
import json, sys
for v in json.load(sys.stdin):
    print(f"{v:g}", f"{v:.0f}", f"{v:.1f}", f"{v:.2f}")
''';

void main() {
  test('numbers are written as Python formats them', () async {
    final random = Random(int.parse(Platform.environment['SEED'] ?? '1'));
    final values = <double>[
      0,
      -0.0,
      0.25,
      0.75,
      0.5,
      1.5,
      2.5,
      12345.25,
      12345.75,
      999999.5,
      100000, //
      1000000, 1234567, 0.0001, 0.00001, 123456.5, 123457.5, 1e22, 0.05, 1e-7,
      0.125, 0.375, 99.95, 1e300, 5e-324, 9.5, 0.95, 999999.4, 1e21,
      for (var i = 0; i < 20000; i++)
        switch (random.nextInt(4)) {
          0 => random.nextInt(1 << 32) / 8 - 1000,
          1 => random.nextDouble() * pow(10, random.nextInt(30) - 12),
          2 => random.nextInt(4000) / 2 - 1000,
          _ => random.nextInt(200000) / 1000,
        },
    ];
    final python = await Process.start('python3', ['-c', _python]);
    python.stdin.write(jsonEncode(values));
    await python.stdin.close();
    final lines = await python.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    expect(lines, hasLength(values.length));
    for (final (i, value) in values.indexed) {
      final mine = [
        pythonGeneral(value),
        for (final places in [0, 1, 2]) pythonFixed(value, places),
      ].join(' ');
      expect(mine, lines[i], reason: '$value');
    }
    expect(pythonGeneral(double.nan), 'nan');
    expect(pythonGeneral(double.negativeInfinity), '-inf');
  });
}
