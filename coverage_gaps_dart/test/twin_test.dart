/// Runs the Dart code and the Python code on the same random report: the same
/// words and the same exit code.
@TestOn('linux')
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:coverage_gaps/coverage_gaps.dart';
import 'package:test/test.dart';

/// `SEED=n` gives other random cases, `ROUNDS=n` more of them.
final int _seed = int.parse(Platform.environment['SEED'] ?? '1');
final int _rounds = int.parse(Platform.environment['ROUNDS'] ?? '2000');

const List<String> _paths = [
  'a.py', 'b.py', 'src/a.dart', 'src/żółć.dart', 'lib/x y.kt', //
  'src/😀.go', 'src/\uffee.go', '', './c.py',
];
const List<String> _numbers = [
  '0', '0', '0', '1', '1', '3', ' 2 ', '+4', '1_0', '-1', //
  '18446744073709551616',
];
const List<String> _wrong = ['x', '', '1.5', '1__0', '-', '٣x'];

extension on Random {
  T of<T>(List<T> list) => list[nextInt(list.length)];
  bool get rarely => nextInt(60) == 0;
  String get hits => rarely ? of(_wrong) : of(_numbers);
  String get line => rarely ? of(_wrong) : '${1 + nextInt(30)}';
  List<T> some<T>(int most, T Function() make) => [
    for (var i = nextInt(most + 1); i > 0; i--) make(),
  ];
}

String _lcov(Random r) {
  String entry() => switch (r.nextInt(12)) {
    0 => 'end_of_record',
    1 => 'FNF:3',
    2 => 'DA:${r.line},${r.hits},abc',
    3 => 'DA:${r.line}${r.rarely ? '' : ',1'}',
    < 7 =>
      'BRDA:${r.line},${r.nextInt(3)},${r.of(['0', '1', '2', '-', 'x'])}'
          ',${r.of(['-', '0', '1', '7', ''])}${r.rarely ? ',' : ''}',
    _ => '${r.of(['', '', '', ' '])}DA:${r.line},${r.hits}',
  };
  return [
    if (r.nextInt(8) > 0) 'TN:',
    for (var i = 1 + r.nextInt(4); i > 0; i--) ...[
      'SF:${r.of(_paths)}',
      ...r.some(14, entry),
      if (r.nextBool()) 'end_of_record',
    ],
  ].join(r.of(['\n', '\n', '\r\n', '\r']));
}

String _quoted(String text) => '"${const HtmlEscape().convert(text)}"';

String _cobertura(Random r) {
  String line() {
    final total = r.nextInt(4);
    final part = '(${r.nextInt(total + 2)}/$total)';
    return '<line${r.rarely ? '' : ' number="${r.line}"'}'
        '${r.rarely ? '' : ' hits="${r.hits}"'}'
        '${r.nextInt(3) > 0 ? '' : ' condition-coverage="50% $part"'}/>';
  }

  String type([int depth = 0]) =>
      '<class${r.rarely ? '' : ' filename=${_quoted(r.of(_paths))}'}>'
      '<methods>${r.some(2, line).join()}</methods>'
      '<lines>${r.some(12, line).join('\n')}</lines>'
      '${depth == 0 && r.nextInt(5) == 0 ? type(1) : ''}</class>';
  final space = r.rarely ? ' xmlns="urn:x"' : '';
  return '${r.nextBool() ? '<?xml version="1.0" ?>\n' : ''}'
      '${r.nextBool() ? '<!-- made by a test -->' : ''}'
      '<coverage version="7"$space><packages><package name="p"><classes>'
      '${r.some(4, type).join('\n')}'
      '</classes></package></packages></coverage>\n';
}

String _jacoco(Random r) {
  String line() =>
      '<line nr="${r.line}" mi="0" ci="${r.hits}"'
      '${r.nextBool() ? '' : ' mb="${r.nextInt(3)}" cb="${r.nextInt(3)}"'}/>';
  String source() =>
      '<sourcefile name=${_quoted(r.of(_paths))}>'
      '${r.some(12, line).join()}<counter type="LINE"/></sourcefile>';
  String package() =>
      '<package name=${_quoted(r.of(['', 'com/x', 'pl']))}>'
      '${r.some(3, source).join()}</package>';
  final packages = r.some(3, package).join();
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE report PUBLIC "-//JACOCO//DTD Report 1.1//EN" "report.dtd">',
    '<report name="x">',
    if (r.nextBool()) packages else '<group name="g">$packages</group>',
    '</report>',
  ].join();
}

String _json(Random r) {
  List<Object?> lines() => r.some(9, () => 1 + r.nextInt(30));
  Object? file() => r.rarely
      ? r.of([null, 3, 'x', <int>[]])
      : {
          if (!r.rarely) 'executed_lines': lines(),
          if (!r.rarely) 'missing_lines': r.rarely ? null : lines(),
          if (r.nextBool())
            'missing_branches': r.some(
              4,
              () => [r.nextInt(30) - 9, if (!r.rarely) r.nextInt(30) - 9],
            ),
          if (r.nextBool())
            'summary': {if (r.nextBool()) 'covered_branches': r.nextInt(5)},
        };
  final report = {
    'meta': {'version': '7'},
    if (!r.rarely)
      'files': r.rarely
          ? r.of([null, <int>[], 'x'])
          : {for (final path in r.some(5, () => r.of(_paths))) path: file()},
  };
  return r.nextBool()
      ? jsonEncode(report)
      : const JsonEncoder.withIndent('  ').convert(report);
}

String _report(Random r) {
  final text = r.of([_lcov, _cobertura, _jacoco, _json])(r);
  return switch (r.nextInt(25)) {
    0 => text.substring(0, r.nextInt(text.length + 1)),
    1 => '\n \t$text',
    2 => '$text\n ',
    3 => r.of(['', 'hello', '<other/>', '{}', '{nope', '<coverage/>', 'SF:']),
    _ => text,
  };
}

List<String> _words(Random r, String report) {
  String number() => r.of(['0', '1', '2', '5', '-3', ' 1 ', 'x', '1.5', '1_0']);
  final words = [
    [if (r.rarely) '$report.gone' else report],
    if (r.nextBool()) ['--json'],
    if (r.nextInt(3) == 0) ['--max-files', number()],
    if (r.nextInt(3) == 0) ['--min-missed=${number()}'],
    if (r.nextInt(3) == 0)
      [
        r.of(['--path-prefix', '--path']),
        r.of(['src', './', 'src/ż', '', 'q']),
      ],
    if (r.rarely)
      [
        r.of(['--m', '--help', '-h', '--nope', 'more', '--json=1']),
      ],
  ]..shuffle(r);
  return [for (final word in words) ...word];
}

/// The reason in a broken report comes from the parser, so it may differ.
String _error(String text) => text.replaceFirstMapped(
  RegExp(r'^(coverage-gaps: malformed \w+ report [^:]*): [^]*$'),
  (match) => match[1]!,
);

void main() {
  test('random reports say the same as in Python', () async {
    final folder = Directory.systemTemp.createTempSync('coverage_gaps_twin');
    addTearDown(() => folder.deleteSync(recursive: true));
    final python = await Process.start(
      'python3',
      ['test/twin_driver.py'],
      environment: {'COLUMNS': '80', 'NO_COLOR': '1'},
    );
    addTearDown(python.kill);
    python.stderr.transform(utf8.decoder).listen(stderr.write);
    final answers = StreamIterator(
      python.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    final random = Random(_seed);
    final codes = <Object?, int>{};
    for (var round = 0; round < _rounds; round++) {
      final file = File('${folder.path}/report');
      final text = _report(random);
      final bytes = utf8.encode(text);
      // In XML, Python takes fewer letters for a name.
      final plain = bytes.isNotEmpty && !text.contains('<');
      if (random.rarely && plain) {
        bytes[random.nextInt(bytes.length)] = 0xff;
      }
      file.writeAsBytesSync(bytes);
      final words = _words(random, file.path);
      python.stdin.writeln(jsonEncode(words));
      expect(await answers.moveNext(), isTrue, reason: 'Python ended');
      final [code, out, err] = jsonDecode(answers.current) as List<Object?>;
      final (said, warned) = (StringBuffer(), StringBuffer());
      final mine = runCoverageGaps(words, out: said, err: warned);
      expect(
        [mine, '$said', _error('$warned')],
        [code, out, _error(err! as String)],
        reason: 'SEED=$_seed round $round: $words\n$text',
      );
      codes[code] = (codes[code] ?? 0) + 1;
    }
    if (_rounds >= 500) expect(codes.keys, containsAll([0, 1, 2]));
    printOnFailure('$codes');
  });
}
