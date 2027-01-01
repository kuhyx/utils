import 'dart:io';

import 'package:coverage_gaps/coverage_gaps.dart';
import 'package:test/test.dart';

const String _lcov = '''
TN:
SF:a.py
DA:1,1
DA:2,0
DA:3,0
DA:4,1
DA:5,0
BRDA:4,0,0,1
BRDA:4,0,1,-
end_of_record
SF:b.py
DA:1,3
end_of_record
SF:a.py
DA:2,0
end_of_record
''';

(int, String, String) _run(String text, [List<String> words = const []]) {
  final folder = Directory.systemTemp.createTempSync('coverage_gaps_rules');
  addTearDown(() => folder.deleteSync(recursive: true));
  final file = File('${folder.path}/report')..writeAsStringSync(text);
  final (out, err) = (StringBuffer(), StringBuffer());
  final code = runCoverageGaps([file.path, ...words], out: out, err: err);
  return (code, '$out', '$err');
}

void main() {
  test('gaps are 1 and name each line', () {
    final (code, out, err) = _run(_lcov);
    expect(code, 1);
    expect(out, '''
# Coverage gaps

Format: lcov. Total: 1 files with gaps, 3 missed lines, 1 missed branches.

Write tests that cover every item below, then re-run the report.

## 1. `a.py` - 42.9% covered
- missed lines (3): 2-3, 5
- missed branches (1) at lines: 4
''');
    expect(err, isEmpty);
  });

  test('all covered is 0', () {
    final (code, out, _) = _run('SF:a\nDA:1,1\n');
    expect(code, 0);
    expect(out, endsWith('\n\nNo coverage gaps.\n'));
  });

  test('a list of the wrong type is a broken report, not a crash', () {
    const report = '{"files": {"a": {"missing_lines": ["1", "3"]}}}';
    final (code, out, err) = _run(report);
    expect(code, 2);
    expect(out, isEmpty);
    expect(err, contains('malformed json report'));
  });

  test('a byte order mark is no reason to refuse a report', () {
    expect(_run('\ufeffSF:a\nDA:1,0\n').$1, 1);
  });

  test('a file that is not there is 2', () {
    final err = StringBuffer();
    expect(runCoverageGaps(['/nope/x'], err: err), 2);
    expect(
      '$err',
      'coverage-gaps: cannot read /nope/x: No such file or directory\n',
    );
  });

  test('ranges', () {
    expect(compactRanges([]), '');
    expect(compactRanges([40, 12, 13, 14, 18, 17, 18]), '12-14, 17-18, 40');
  });
}
