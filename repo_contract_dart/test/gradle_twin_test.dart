/// Runs the Python twin on the same random scripts and icons, for as long as it
/// exists.
@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/gradle_blocks.dart';
import 'package:repo_contract/src/label_widths.dart';
import 'package:repo_contract/src/png_ink.dart';
import 'package:test/test.dart';

import 'samples.dart';
import 'twin.dart';

const String _gradle = '''
import json, sys
from repo_contract import gradle_blocks as g
for text in json.load(sys.stdin):
    print(json.dumps([[[b.path, b.start, b.body, g.variant(b), g.where(b)]
      for b in g.blocks(text)], g.suffixed_variants(text),
      g.placeholder_values(text, "appLabel"),
      g.placeholder_values(text, "appLabel", unsuffixed_only=True)]))
''';

const String _icons = '''
import json, random, sys
from pathlib import Path
from repo_contract import png_ink
from repo_contract.tests import pngkit as k
folder, seed, count = json.load(sys.stdin)
r = random.Random(seed)
def disk(**more):
    rows = k.disk_rows(r.choice([340, 340, 329, 330, 351, 200.5]),
      512 + r.choice([0, 0, 1.5, 2.5, 40]), 512 + r.choice([0, 0, -1, 3]))
    return k.encode(rows, **more)
def broken():
    data = bytearray(disk())
    data[r.randrange(len(data))] ^= 1 << r.randrange(8)
    return bytes(data)
kinds = [disk, disk, lambda: disk(filters=lambda y: y % 5),
  lambda: disk(filters=lambda y: r.randrange(1, 5)), lambda: disk(colour=2),
  lambda: disk(interlace=1), lambda: disk(iend=False), broken,
  lambda: disk()[:r.randrange(60)], lambda: k.encode([k.CLEAR * 1024] * 1024),
  lambda: k.encode([k.FAINT * 1024] * 1024),
  lambda: k.encode([k.INK * 1024] * 1023),
  lambda: k.encode([k.INK * 8] * 8, size=8), lambda: k.SIG]
for i in range(count):
    path = Path(folder, f"{i}.png")
    path.write_bytes(kinds[i % len(kinds)]())
    try:
        print(json.dumps(png_ink.icon_problems(path, "a/b.png")))
    except Exception as error:
        print(json.dumps(["crash"]))
print(json.dumps(png_ink.icon_problems(Path(folder, "none"), "none")))
''';

// The words of zlib differ, and Python crashes on a broken IHDR.
List<String> _rough(List<Object?> problems) => [
  for (final problem in problems.cast<String>())
    problem.contains('corrupt') || problem.contains('truncated')
        ? 'bad data'
        : (problem.contains('broken IHDR') ? 'crash' : problem),
];

void main() {
  test('random gradle scripts are read alike', () async {
    final random = seeded();
    final texts = [
      for (var i = 0; i < cases(3000); i++)
        mutated(random, gradleSamples, extra: gradleBits, most: 12),
    ];
    final theirs = await python(_gradle, texts);
    for (final (i, text) in texts.indexed) {
      List<Object?> rows(List<(String, String?)> values) => [
        for (final (name, value) in values) [name, value],
      ];
      final mine = [
        [
          for (final b in gradleBlocks(text))
            [b.path, b.start, b.body, b.variant, b.where],
        ],
        suffixedVariants(text),
        rows(placeholderValues(text, 'appLabel')),
        rows(placeholderValues(text, 'appLabel', unsuffixedOnly: true)),
      ];
      expect(plain(mine), theirs[i], reason: text);
    }
  });

  test('icons are measured alike', () async {
    final folder = scratch().path;
    final count = cases(28);
    final seed = seeded().nextInt(1 << 30);
    final theirs = await python(_icons, [folder, seed, count]);
    for (var i = 0; i < count; i++) {
      final mine = iconProblems(PythonPath('$folder/$i.png'), 'a/b.png');
      expect(_rough(mine), _rough(theirs[i]! as List), reason: 'icon $i');
    }
    final [none as String] = theirs.last! as List;
    expect(none, contains('none is unreadable: '));
    expect(iconProblems(PythonPath('$folder/none'), 'none'), [
      'none is unreadable: No such file or directory',
    ]);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('label widths are the same table', () async {
    final [widths as Map] = await python(
      'import json; from repo_contract import label_widths as l; '
      'print(json.dumps(dict(l.ADVANCE, max=l.MAX_WIDTH)))',
      null,
    );
    expect(widths.remove('max'), maxLabelWidth);
    expect(widths.length, 52);
    widths.forEach((letter, width) => expect(labelWidth('$letter'), width));
    expect(Directory('..').existsSync(), isTrue);
  });
}
