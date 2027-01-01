@TestOn('linux')
library;

import 'dart:io';

import 'package:test/test.dart';

import '../tool/generate.dart' as generate;
import '../tool/src/emit.dart' as emit;
import '../tool/src/logo.dart';
import '../tool/src/tokens.dart';

const _credit = '../kuhy_credit';

Matcher _refuses(String words) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', contains(words)),
);

String _svg(String body) =>
    '<svg viewBox="0 0 10 10"><rect id="field" fill="#000000"/>$body</svg>';
String _path(String d) => _svg('<path fill="#FFFFFF" d="$d"/>');

void main() {
  late Directory temp;
  late String copy;
  final said = <String>[];
  int run(List<String> args) => generate.run(args, say: said.add);

  setUp(() {
    said.clear();
    temp = Directory.systemTemp.createTempSync('credit');
    copy = '${temp.path}/kuhy_credit';
    for (final path in [
      'kuhy_credit/credit.json',
      'unified-design-system/logo/final/kuhy.svg',
      'web_ui/src/tokens.css',
    ]) {
      final target = File('${temp.path}/$path');
      target.parent.createSync(recursive: true);
      File('../$path').copySync(target.path);
    }
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('every generated file in the repo matches the sources', () {
    expect(run(['--check', '--dir', _credit]), 0);
    expect(said.single, 'all 7 stacks in sync');
  });

  test('the logo gives polygons that do not touch', () {
    final logo = parseLogo(
      File('../unified-design-system/logo/final/kuhy.svg').readAsStringSync(),
    );
    expect((logo.size, logo.field), (512, '#211D1B'));
    expect(
      [for (final s in logo.shapes) s.fill],
      ['#B8862E', '#B8862E', '#ECEAE9', '#ECEAE9'],
    );
  });

  test('art that a plain fill would draw wrong is refused', () {
    expect(
      () => parseLogo(_path('M1 1L5 1L5 5ZM2 2L6 2L6 6Z')),
      _refuses('overlap'),
    );
    expect(
      () => parseLogo(_path('M1 1C5 1 5 5 1 1Z')),
      _refuses('unsupported'),
    );
    expect(() => parseLogo(_path('M0 0L9 0L9 9')), _refuses('without Z'));
    expect(() => parseLogo(_path('M0 0L9 0;L5 5Z')), _refuses('unparsed'));
    expect(() => parseLogo(_path('M0 0L9Z')), _refuses('pairs'));
    expect(
      () => parseLogo(_svg('<g transform="translate(5 5)"/>')),
      _refuses('transform'),
    );
    expect(
      () => parseLogo('<svg viewBox="0 0 10 10"></svg>'),
      _refuses('field'),
    );
    expect(
      parseLogo(_path('M.5 0L100 0L100 100Z')).shapes.single.points.first,
      0.5,
    );
  });

  test('tokens give a dark and a light palette', () {
    final tokens = parseTokens(
      File('../web_ui/src/tokens.css').readAsStringSync(),
    );
    expect(tokens.dark, (
      bg: '#211d1b',
      surface: '#2b2624',
      border: tokens.dark.border,
      text: '#eceae9',
      focus: '#e2bc68',
    ));
    expect((tokens.light.bg, tokens.light.focus), ('#f6f4f3', '#674e1a'));
    expect((tokens.radius, tokens.spaceSm, tokens.spaceMd), (12, 8, 16));
    expect(() => parseTokens(''), _refuses('--bg'));
    expect(
      () => parseTokens(':root { --bg: #000000; }'),
      _refuses('--surface-1'),
    );
  });

  test('a write makes every stack match, and one edit names its stack', () {
    expect(generate.drift(copy), generate.stacks.keys);
    expect(run(['--dir', copy]), 0);
    expect(generate.drift(copy), isEmpty);
    expect(
      File('$copy/terminal/kuhy-credit.sh').statSync().modeString(),
      'rwxr-xr-x',
    );
    for (final MapEntry(key: stack, value: (path, _))
        in generate.stacks.entries) {
      final file = File('$copy/$path');
      final good = file.readAsStringSync();
      file.writeAsStringSync(good.replaceAll('duckdns.org', 'example.org'));
      said.clear();
      expect(run(['--check', '--dir', copy]), 1);
      expect(said.first, startsWith('drift: $stack ('));
      expect(said, hasLength(2));
      file.writeAsStringSync(good);
    }
  });

  test('a fault in the sources changes no file', () {
    final json = File('$copy/credit.json');
    json.writeAsStringSync(
      json.readAsStringSync().replaceAll('by kuhy', 'by 100%'),
    );
    expect(run(['--dir', copy]), 1);
    expect(said.single, contains('TeX'));
    expect(Directory('$copy/web').existsSync(), isFalse);
  });

  test('a wrong argument gives code 2', () {
    expect(run(['--chek']), 2);
    expect(run(['--check', 'x']), 2);
  });

  test('GDScript text has the quotes of gdformat', () {
    expect(emit.gdString('a"b'), "'a\"b'");
    expect(emit.gdString("a'b\""), r'''"a'b\""''');
    expect(emit.gdString('plain'), '"plain"');
  });

  test('a dollar sign stays a dollar sign in Dart', () {
    expect(
      emit.dart((
        url: r'a$b',
        text: 'c',
        svg: '',
        logo: (size: 1, field: '#000000', shapes: const []),
        tokens: parseTokens(
          File('../web_ui/src/tokens.css').readAsStringSync(),
        ),
      )),
      contains(r'creditUrl = "a\$b";'),
    );
  });
}
