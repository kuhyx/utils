/// Compares lines, character classes and paths with live Python.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const String driver = r'''
import json, re, sys
from pathlib import Path
for line in sys.stdin:
    kind, a, b = json.loads(line)
    if kind == "lines":
        out = a.splitlines()
    elif kind == "class":
        out = [bool(re.fullmatch(r"\w", a)), bool(re.fullmatch(r"\s", a))]
    else:
        p, q = Path(a), Path(b)
        rel = str(p.relative_to(q)) if p.is_relative_to(q) else None
        out = [str(p), list(p.parts), p.name, p.stem, p.suffix, str(p / b), rel,
               (p > q) - (p < q)]
    print(json.dumps(out))
''';

final RegExp word = RegExp('^[$pythonWordClass]\$', unicode: true);
final RegExp space = RegExp('^[$pythonSpaceClass]\$', unicode: true);

Object? runDart(String kind, String a, String b) {
  if (kind == 'lines') return pythonSplitLines(a);
  if (kind == 'class') return [word.hasMatch(a), space.hasMatch(a)];
  final (p, q) = (PythonPath(a), PythonPath(b));
  return [
    p.text, p.parts, p.name, p.stem, p.suffix, (p / b).text, //
    p.relativeTo(q)?.text, p.compareTo(q).sign,
  ];
}

void main() {
  test('lines, classes and paths equal Python', () async {
    final random = Random(7);
    String pick(List<String> from, int most) => [
      for (var i = random.nextInt(most); i > 0; i--)
        from[random.nextInt(from.length)],
    ].join();
    const ends = [
      'a', 'b', '\n', '\r', '\r\n', '\x0b', '\x0c', '\x1c', '\x1d', '\x1e', //
      '\x1f', '\x85', '\u2028', '\u2029', '\ufeff', ' ',
    ];
    const bits = ['/', '/', '.', '.', 'a', 'b', 'é', '\u{1f600}', '\uff5e'];
    final calls = <(String, String, String)>[
      for (var i = 0; i < 2000; i++) ('lines', pick(ends, 9), ''),
      for (var i = 0; i < 6000; i++) ('path', pick(bits, 9), pick(bits, 5)),
      for (var rune = 0; rune < 0x3100; rune++)
        ('class', String.fromCharCode(rune), ''),
    ];
    final python = await Process.start('python3', ['-c', driver]);
    final answers = python.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    for (final (kind, a, b) in calls) {
      python.stdin.writeln(jsonEncode([kind, a, b]));
    }
    await python.stdin.close();
    final expected = await answers;
    expect(expected, hasLength(calls.length));
    final wrong = <String>[];
    for (final (i, (kind, a, b)) in calls.indexed) {
      final mine = jsonEncode(runDart(kind, a, b));
      final theirs = jsonEncode(jsonDecode(expected[i]));
      if (mine != theirs) {
        wrong.add('$kind ${jsonEncode([a, b])}: $mine, not $theirs');
      }
    }
    expect(wrong.take(20), isEmpty);
  });

  test('a file keeps its byte order mark and gets Unix line ends', () {
    final dir = Directory.systemTemp.createTempSync('text');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/a')
      ..writeAsBytesSync([0xef, 0xbb, 0xbf, 0x61, 13, 10, 0x62, 13, 0x63]);
    expect(pythonReadText(file.path), '\ufeffa\nb\nc');
    file.writeAsBytesSync([0xff, 0xfe]);
    expect(pythonReadText(file.path), isNull);
    expect(pythonReadText(dir.path), isNull);
  });
}
