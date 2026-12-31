@TestOn('linux')
library;

import 'dart:io';

import 'package:repo_contract/src/visibility.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  test('paths are resolved as in Python', () async {
    final random = seeded();
    final root = scratch().path;
    Directory('$root/a/b/c').createSync(recursive: true);
    for (final MapEntry(:key, :value) in {
      'a/up': '..', 'a/b/far': '$root/a', 'gone': 'a/none/x', //
      'a/b/chain': 'far/up/gone', 'direct': 'a/b',
    }.entries) {
      Link('$root/$key').createSync(value);
    }
    const parts = [
      'a', 'b', 'c', '..', '.', 'up', 'far', 'gone', 'chain', 'direct', 'no', //
    ];
    final input = [
      for (var i = 0; i < cases(3000); i++)
        [
          root,
          for (var n = random.nextInt(8); n > 0; n--) pick(random, parts),
        ].join('/'),
    ];
    final theirs = await python('''
import json, sys
from pathlib import Path
for p in json.load(sys.stdin): print(json.dumps(str(Path(p).resolve())))
''', input);
    for (final (i, path) in input.indexed) {
      expect(resolved(path), theirs[i], reason: path);
    }
  });
}
