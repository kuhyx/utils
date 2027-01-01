@Timeout(Duration(minutes: 20))
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/conformance.dart';
import 'package:unified_design_system/src/logo_check.dart';
import 'package:unified_design_system/src/make_logo_sheet.dart';
import 'package:unified_design_system/src/palette_check.dart';
import 'package:unified_design_system/src/ramp_check.dart';
import 'package:unified_design_system/src/structural_check.dart';

import 'support.dart';

/// Into how many suites the cases go.
const int _parts = 3;

/// The tests of one [part]: `twin_<part>_test.dart` share the cases out, and
/// run side by side.
void twinTests(int part) {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60') ~/ _parts;
  final random = Random(seed * _parts + part);
  final codes = <String, int>{};
  late Directory place;
  setUp(() => place = Directory.systemTemp.createTempSync('uds_twin'));
  tearDown(() => place.deleteSync(recursive: true));
  tearDownAll(() {
    if (Platform.environment['SHOW'] != null) stdout.writeln(codes);
  });

  T any<T>(List<T> some) => some[random.nextInt(some.length)];
  void count(String program, Outcome outcome) => codes.update(
    '$program ${outcome.$1}',
    (times) => times + 1,
    ifAbsent: () => 1,
  );

  /// [text] with a few lines dropped, doubled, moved or changed.
  String edited(String text) {
    final lines = text.split('\n');
    for (var left = random.nextInt(4); left > 0; left--) {
      final at = random.nextInt(lines.length);
      final line = lines[at];
      switch (random.nextInt(6)) {
        case 0:
          lines.removeAt(at);
        case 1:
          lines.insert(at, any(lines));
        case 2:
          lines[at] = line.replaceFirst(
            RegExp('[0-9]'),
            '${random.nextInt(10)}',
          );
        case 3:
          lines[at] = line.replaceFirst(RegExp('[a-z](?=[a-z`:])'), 'q');
        case 4:
          lines[at] = '$line ${any(['/*', '*/', '@media', '# ', '·', '`'])}';
        case _:
          final digits = List.generate(6, (_) => random.nextInt(16));
          lines[at] = line.replaceFirst(
            RegExp('(?<=#|0xFF)[0-9A-Fa-f]{6}'),
            digits.map((digit) => digit.toRadixString(16)).join(),
          );
      }
    }
    return lines.join('\n');
  }

  /// A test without random cases: the first part has it.
  void once(String name, Future<void> Function() body) {
    if (part == 0) test(name, body);
  }

  test('the checks of the tokens say the same on edited sources', () async {
    final scripts = '${place.path}/unified-design-system/scripts';
    for (final file in Directory('$design/scripts').listSync()) {
      if (file is File) {
        put('$scripts/${file.uri.pathSegments.last}', file.readAsStringSync());
      }
    }
    final real = {
      for (final path in {...paletteFiles.values, ...structuralFiles.values})
        path: File('$design/../$path').readAsStringSync(),
    };
    final environment = {
      'UNIFIED_DESIGN_SYSTEM': '${place.path}/unified-design-system',
    };
    for (var round = 0; round < rounds; round++) {
      // Most edits in files of their own, so that not every round ends early.
      final some = any([...real.keys, null]);
      real.forEach((path, text) {
        final touched = some == null || path == some;
        put('${place.path}/$path', touched ? edited(text) : text);
      });
      for (final (program, run) in [
        ('palette_check', runPaletteCheck),
        ('structural_check', runStructuralCheck),
      ]) {
        final twin = await python(program, [], scripts: scripts);
        final mine = await dart(
          (out, err) => run(environment: environment, out: out, err: err),
        );
        expect(mine, twin, reason: 'SEED=$seed round $round $program');
        count(program, mine);
      }
    }
  });

  test('random colours for charts get the same answers', () async {
    final script = File('$design/scripts/ramp_check.py').readAsStringSync();
    for (var round = 0; round < rounds; round++) {
      final ramp = shippedRamp.map((name, colour) {
        if (random.nextInt(3) > 0) return MapEntry(name, colour);
        final value = random.nextInt(1 << 24).toRadixString(16);
        return MapEntry(name, '#${value.padLeft(6, '0').toUpperCase()}');
      });
      var changed = script;
      for (final name in ramp.keys) {
        changed = changed.replaceFirst(
          '"$name": "${shippedRamp[name]}"',
          '"$name": "${ramp[name]}"',
        );
      }
      put('${place.path}/ramp_check.py', changed);
      final twin = await python('ramp_check', [], scripts: place.path);
      final mine = await dart((out, _) async {
        final checks = checkRamp(ramp);
        tell(checks, out);
        return summary(checks, out);
      });
      expect(mine, twin, reason: 'SEED=$seed round $round $ramp');
      count('ramp_check', mine);
    }
  });

  /// A file of code with tokens, colours, sizes and comments in it.
  String code() => List.generate(random.nextInt(12), (_) {
    const bits = [
      ...['var(--a)', 'AppPalette.bg', 'AppRadius.é', 'Theme.of(context)'],
      ...['xAppPalette.bg', 'colorScheme.primary', 'textTheme.', '--x: 3px;'],
      ...['#fff', '#12345678', '#12345', '0xFF112233', '#abcdefg', '#ffé'],
      ...['0px', '0.0pt', '12px', '1.5pt', '.5px', '-3px', '٣px', '00px'],
      ...['//', 'http://x', '/*', '*/', '@media (', '@container', '\u2028'],
      ...[
        '}',
        ';',
        '\r\n',
        '\r',
        '\x0c',
        ' ',
        'é',
        '😀',
        '--ü-b :',
        '--y:#aaa',
      ],
    ];
    final line = List.generate(random.nextInt(8), (_) => any(bits));
    return line.join(any(['', ' ']));
  }).join('\n');

  test('random repos get the same report', () async {
    const names = [
      ...['a.css', 'b.ts', 'c.tsx', 'd.astro', 'e.dart', 'é.css', 'Theme.ts'],
      ...['tokens.css', '_colours.css', 'colormap.css', 'a.g.dart', 'x.d.ts'],
      ...['a.test.ts', 'b_test.dart', 'note.md', '.css', 'pubspec.yaml'],
      ...['package.json', 'astro.config.mjs', 'palette-old.css'],
    ];
    const folders = ['web', 'lib', 'build', 'TOTAL', 'ż😀', 'tests', 'a-b'];
    final repo = '${place.path}/repo';
    String? earlier;
    for (var round = 0; round < rounds; round++) {
      if (Directory(repo).existsSync()) {
        Directory(repo).deleteSync(recursive: true);
      }
      Directory(repo).createSync();
      for (var left = random.nextInt(16); left > 0; left--) {
        final deep = List.generate(random.nextInt(4), (_) => any(folders));
        put([repo, ...deep, any(names)].join('/'), code());
      }
      if (random.nextInt(4) == 0) {
        Link('$repo/linked').createSync('$repo/web');
        Link('$repo/gone.css').createSync('$repo/nothing');
        Link('$repo/there.css').createSync('$design/../web_ui/src/ui.css');
        Link('$repo/astro.config.ts').createSync('nothing');
      }
      final previous = '${place.path}/previous.json';
      put(previous, switch (random.nextInt(8)) {
        0 => any(['[]', '{}', '{"surfaces": [1], "totals": {}}']),
        1 =>
          '{"surfaces": [{"name": "."}, {"name": 1, "token_usages": "x"}], '
              '"totals": {"token_usages": true, "raw_literals": 1e300, '
              '"conformance": NaN}}',
        _ => earlier ?? '{"surfaces": [], "totals": {}}',
      });
      for (final words in [
        [repo],
        [repo, '--json'],
        ['--previous', previous, repo],
        ['--json', '--prev=$previous', '$repo/../repo/'],
      ]) {
        final twin = await python('conformance', words);
        final mine = await dart(
          (out, err) => runConformance(words, out: out, err: err),
        );
        expect(mine, twin, reason: 'SEED=$seed round $round $words');
        count('conformance', mine);
        if (words.last == '--json') earlier = mine.$2;
      }
    }
  });

  once('every command line gets the same words', () async {
    final programs = {
      'conformance': runConformance,
      'logo_check': runLogoCheck,
      'make_logo_sheet': runMakeLogoSheet,
    };
    for (final MapEntry(key: program, value: run) in programs.entries) {
      for (final words in [
        ['-h'],
        ['--nothing', 'x'],
        ['one', 'two', 'three'],
        ['--out'],
        ['--json=1', 'x'],
        ['${place.path}//none/'],
        ['${place.path}/none', '--previous', 'x'],
        ['--dir', '${place.path}/./none'],
        ['--dir', place.path],
      ]) {
        final twin = await python(program, words);
        final mine = await dart((out, err) => run(words, out: out, err: err));
        expect(mine, twin, reason: '$program $words');
      }
    }
  });

  group('pictures', () {
    Future<void> same(String one, String two) async {
      final done = await Process.run('python3', ['test/pixels.py', one, two]);
      expect(done.exitCode, 0, reason: '$one: ${done.stderr}');
    }

    Future<void> checked(String svg) async {
      final (one, two) = ('${place.path}/one.png', '${place.path}/two.png');
      final twin = await python('logo_check', [svg, '--out', one]);
      final mine = await dart(
        (out, err) => runLogoCheck([svg, '--out', two], out: out, err: err),
      );
      expect((twin.$1, twin.$3), (0, ''));
      expect(mine, (0, '$two\n', ''));
      await same(one, two);
    }

    once('the checks of every logo have the same pixels', () async {
      for (final file in Directory('$design/logo').listSync(recursive: true)) {
        if (file.path.endsWith('.svg')) await checked(file.path);
      }
    });

    test('so have drawings that one can partly see through', () async {
      for (var round = 0; round < rounds ~/ 4; round++) {
        int at() => random.nextInt(512);
        final marks = List.generate(4, (_) {
          final colour = any(['#211d1b', '#B8862E', '#b8862e', 'teal']);
          return '<circle cx="${at()}" cy="${at()}" r="${at() ~/ 2}" '
              'id="${any(['field', 'mark'])}" fill="$colour" '
              'opacity="${random.nextDouble()}"/>';
        });
        put(
          '${place.path}/a.svg',
          [
            '<?xml version="1.0" encoding="UTF-8"?><!-- é -->',
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">',
            '<g id="${any(['field', 'g'])}">${marks.first}</g>',
            ...marks.skip(1),
            '</svg>',
          ].join('\n'),
        );
        await checked('${place.path}/a.svg');
      }
    });

    once('the contact sheet has the same pixels', () async {
      final (one, two) = ('${place.path}/one.png', '${place.path}/two.png');
      final words = ['--dir', '$design/logo', '--out'];
      expect(await python('make_logo_sheet', [...words, one]), (
        0,
        '$one\n',
        '',
      ));
      final mine = await dart(
        (out, err) => runMakeLogoSheet([...words, two], out: out, err: err),
      );
      expect(mine, (0, '$two\n', ''));
      await same(one, two);
    });

    once('a logo that breaks the rules is refused in the same words', () async {
      final good = File(
        '$design/tests/fixtures/logo-fixture.svg',
      ).readAsStringSync();
      const breaks = [
        ('<path', '<linearGradient id="g"/><path'),
        ('<path', "<text>k</text><path font-family='In\"ter' class='a'"),
        ('<path', '<path filter="url(#f)" style="fill:red"'),
        ('<path', '<x:path xmlns:x="a" x:style="b" x:fill="&lt;é\'"'),
        ('stroke="#B8862E"', 'stroke="#FF0000"'),
        ('<rect', '<rect stroke-width="4 é"'),
        ('stroke-width="40"', 'stroke-width="39"'),
        ('id="field" ', ''),
        ('viewBox="0 0 512 512"', 'viewBox="0 0 100 100"'),
      ];
      for (final (at, (from, to)) in breaks.indexed) {
        // Two of these on one element could give it an attribute twice.
        final other = breaks[6 + random.nextInt(3)];
        put(
          '${place.path}/${any(['b', 'é', 'A'])}$at.svg',
          good.replaceFirst(from, to).replaceFirst(other.$1, other.$2),
        );
      }
      final words = ['--dir', place.path];
      final mine = await dart(
        (out, err) => runMakeLogoSheet(words, out: out, err: err),
      );
      expect(mine, await python('make_logo_sheet', words));
      expect(mine.$1, 1);
    });
  });
}
