import 'dart:io';

import 'package:test/test.dart';
import 'package:unified_design_system/src/conformance.dart';
import 'package:unified_design_system/src/conformance_count.dart';
import 'package:unified_design_system/src/logo_check.dart';
import 'package:unified_design_system/src/make_logo_sheet.dart';
import 'package:unified_design_system/src/palette_check.dart';
import 'package:unified_design_system/src/structural_check.dart';

import 'support.dart';

/// The real sources, and what Python does in another way: see `CLAUDE.md`.
void main() {
  late String place;
  final good = File(
    '$design/tests/fixtures/logo-fixture.svg',
  ).readAsStringSync();
  setUp(() => place = Directory.systemTemp.createTempSync('uds_rules').path);
  tearDown(() => Directory(place).deleteSync(recursive: true));

  Future<Outcome> check(List<String> words) =>
      dart((out, err) => runLogoCheck(words, out: out, err: err));

  test('the real sources agree', () async {
    for (final run in [runPaletteCheck, runStructuralCheck]) {
      final (code, out, err) = await dart(
        (out, err) => run(
          environment: {'UNIFIED_DESIGN_SYSTEM': design},
          out: out,
          err: err,
        ),
      );
      expect((code, err), (0, ''));
      expect(out, endsWith('\n0 failing check(s)\n'));
    }
  });

  test('a source that is not there is one line and fails', () async {
    for (final run in [runPaletteCheck, runStructuralCheck]) {
      final (code, out, err) = await dart(
        (out, err) => run(
          environment: {
            'UNIFIED_DESIGN_SYSTEM': '$place/unified-design-system',
          },
          out: out,
          err: err,
        ),
      );
      expect((code, out), (1, ''));
      expect(err, 'cannot read $place/unified-design-system/DOCS-tokens.md\n');
    }
  });

  test('a broken or odd drawing is one line and writes nothing', () async {
    final svg = '$place/a.svg';
    for (final (text, why) in [
      ('<svg', 'cannot render $svg: '),
      ('no drawing', 'cannot render $svg: '),
      (good.replaceFirst('<path', '<path d="M0 0"'), 'cannot render $svg: '),
    ]) {
      put(svg, text);
      final (code, out, err) = await check([svg]);
      expect((code, out), (1, ''));
      expect(err, startsWith('logo_check: $why'));
      expect('\n'.allMatches(err), hasLength(1));
    }
    expect(Directory(place).listSync(), hasLength(1));
  });

  test('the sheet refuses what is not XML', () async {
    for (final text in [
      '<svg',
      good.replaceFirst('<path', '<path d="M0 0"'),
      good.replaceFirst('<path', '<path xlink:href="#a"'),
    ]) {
      expect(problemsOf(text).single, startsWith('not XML: '));
    }
  });

  test('a picture goes only to a .png that can be written', () async {
    put('$place/a.svg', good);
    for (final to in ['$place/a.jpg', '$place/none/a.png']) {
      final (code, _, err) = await check(['$place/a.svg', '--out', to]);
      expect(code, 1);
      expect(err, contains(to));
      expect('\n'.allMatches(err), hasLength(1));
    }
    expect((await check(['$place/a.svg'])).$1, 0);
    expect(File('$place/a-check.png').existsSync(), isTrue);
  });

  test('an earlier report that is not JSON is one line and 2', () async {
    put('$place/old.json', '{');
    final (code, out, err) = await dart(
      (out, err) => runConformance(
        ['--previous', '$place/old.json', place],
        out: out,
        err: err,
      ),
    );
    expect((code, out), (2, ''));
    expect(err, startsWith('cannot read previous report: '));
  });

  test('a large comment does not stop the count', () {
    final text = '/*${'x ' * 450000}*/a{top:3px}';
    expect(countText(text, '.css'), (tokens: 0, raw: 1));
    expect(countText('${'x ' * 450000}3px', '.ts'), (tokens: 0, raw: 1));
  });
}
