/// Runs Python's own `re` on the same patterns and texts.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const String _driver = '''
import json, re, sys
patterns, texts = json.load(sys.stdin)
out = []
for pattern, multi, dot, case in patterns:
    p = re.compile(pattern, multi * re.M | dot * re.S | case * re.I)
    out.append([[[m.start(), *m.groups()] for m in p.finditer(t)]
                + [bool(p.fullmatch(t)), bool(p.match(t))] for t in texts])
print(json.dumps(out))
''';

const List<String> _patterns = [
  r'\w+', r'\bé?\w', r'\B.', r'[\w.-]+$', r'^\s*(.*?)\s*$', r'\d{2,}', //
  r'(?P<q>["\x27]).*?(?P=q)', r'\{([^{}]*)\}', '{a}|b{,2}c', r'(?<!\w)a\b',
  r'(a)|(\n)', r'\Aa|a\Z', r'[^\s\d]+', r'\<\-\"\!', r'.$', '^', r'$',
  r'[[(]\w', 'x{1}y?', r'\W+', r'\S+\s', r'(\w)\1', r'[a\-\]é]+', r'\D\d',
];
const _letters = 'aabcé٣²1 \n\r\t\u2028\x0b.-{}()[]"\'<!_xy\u0130k\x85🗃𝐀';

/// Where [at] is when each character counts as one; null inside a pair.
int? _place(String text, int at) {
  final trail = at < text.length && text.codeUnitAt(at) & 0xfc00 == 0xdc00;
  return trail ? null : text.substring(0, at).runes.length;
}

void main() {
  test('the middle of an emoji is no start and no end', () {
    expect(pythonRegExp(r'\s*\+?', full: true).hasMatch('a🗃b'), isFalse);
    expect(pythonRegExp(r'^\s*$', multiLine: true).hasMatch('a🗃b'), isFalse);
    expect(pythonRegExp(r'\A\s*').allMatches('a🗃b'), hasLength(1));
    expect(pythonRegExp(r'\s*\Z').allMatches('a🗃b'), hasLength(1));
  });

  test('patterns match as in Python', () async {
    final letters = _letters.runes.map(String.fromCharCode).toList();
    final random = Random(int.parse(Platform.environment['SEED'] ?? '3'));
    final texts = [
      for (var i = 0; i < 1500; i++)
        [
          for (var n = random.nextInt(12); n > 0; n--)
            letters[random.nextInt(letters.length)],
        ].join(),
    ];
    final patterns = [
      for (final pattern in _patterns)
        for (var flags = 0; flags < 8; flags++)
          [pattern, flags & 1, flags >> 1 & 1, flags >> 2],
    ];
    final process = await Process.start('python3', ['-c', _driver]);
    process.stdin.write(jsonEncode([patterns, texts]));
    await process.stdin.close();
    final theirs =
        jsonDecode(await process.stdout.transform(utf8.decoder).join()) as List;
    for (final (i, [pattern as String, multi, dot, noCase])
        in patterns.indexed) {
      RegExp make({bool full = false}) => pythonRegExp(
        pattern,
        full: full,
        multiLine: multi == 1,
        dotAll: dot == 1,
        ignoreCase: noCase == 1,
      );
      final (part, whole) = (make(), make(full: true));
      for (final (j, text) in texts.indexed) {
        final mine = [
          for (final match in part.allMatches(text))
            // An empty match may also stand inside a pair, where Python has no
            // place.
            if (_place(text, match.start) case final start?)
              [start, for (var g = 1; g <= match.groupCount; g++) match[g]],
          whole.hasMatch(text),
          part.matchAsPrefix(text) != null,
        ];
        expect(
          mine,
          (theirs[i] as List)[j],
          reason: '$pattern $multi$dot$noCase on ${jsonEncode(text)}',
        );
      }
    }
  });
}
