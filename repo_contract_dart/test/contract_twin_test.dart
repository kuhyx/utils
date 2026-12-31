/// Runs the Python twin on the same random texts, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:repo_contract/src/contract.dart';
import 'package:repo_contract/src/shlex.dart';
import 'package:test/test.dart';

const String _driver = '''
import json, shlex, sys
from repo_contract import contract as c
for text in json.load(sys.stdin):
    try:
        words = shlex.split(text)
    except ValueError:
        words = None
    entries, problems = c.parse_entries(text)
    print(json.dumps([words, c.has_section(text), problems, c.is_verbose(text),
      c.verbose_in_script(text), [[e.key, e.command, e.na_reason,
      c.entry_problems(e)] for e in entries.values()]]))
''';

const List<String> _parts = [
  '## Commands\n', '## Other\n', '```\n', '- run: ', '- test: ', '* lint:', //
  '- test-changed: ', '- coverage-gaps: ', '`', 'n/a', ': ', '(', ')', ' ', //
  'pytest', ' -v', ' -vv ', '--verbose', '--reporter=expanded', '\n', '\n', //
  '--reporter expanded', '<FILL IN>', 'TODO', '...', '"', "'", r'\', '#', //
  'go test ', 'word', 'ż', '\t', '\u00a0', '\u2028', '\r\n', '  ', 'n/a: why',
];

void main() {
  test('6000 random texts are read alike', () async {
    final random = Random(int.parse(Platform.environment['SEED'] ?? '5'));
    final texts = [
      for (var i = 0; i < 6000; i++)
        [
          if (random.nextBool()) _parts.first,
          for (var n = random.nextInt(14); n >= 0; n--)
            _parts[random.nextInt(_parts.length)],
        ].join(),
    ];
    final process = await Process.start(
      'python3',
      ['-c', _driver],
      environment: {'PYTHONPATH': Directory('..').absolute.path},
    );
    final out = process.stdout.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode(texts));
    await process.stdin.close();
    final theirs = const LineSplitter().convert(await out);
    expect(await process.exitCode, 0);
    expect(theirs.length, texts.length);
    for (final (i, text) in texts.indexed) {
      final (entries, problems) = parseEntries(text);
      final mine = [
        shellSplit(text), hasSection(text), problems, isVerbose(text), //
        verboseInScript(text),
        [
          for (final e in entries.values)
            [e.key, e.command, e.reason, entryProblems(e)],
        ],
      ];
      expect(mine, jsonDecode(theirs[i]), reason: jsonEncode(text));
    }
  });
}
