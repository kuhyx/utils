@TestOn('vm')
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  final lines = <String>[];
  setUp(() {
    dir = Directory.systemTemp.createTempSync('gatelock');
    lines.clear();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a new key signs; a changed entry is not genuine', () {
    final keyFile = File('${dir.path}/sub/hmac.key');
    final integrity = LogIntegrity(keyFile: keyFile, warn: lines.add);
    expect(integrity.sign({'a': 1}), isNull);
    expect(integrity.generate(), hasLength(32));
    final entry = <String, Object?>{'a': 1};
    entry['hmac'] = integrity.sign(entry);
    expect(integrity.verify(entry), isTrue);
    expect(integrity.verify({...entry, 'a': 2}), isFalse);
    // Python stops with a TypeError here.
    expect(integrity.verify({...entry, 'hmac': 'ż' * 64}), isFalse);
    keyFile.deleteSync();
    expect(integrity.verify(entry), isFalse);
    expect(lines, hasLength(2));
  });

  test('a key that cannot be written is no key', () {
    final file = File('${dir.path}/file')..createSync();
    final integrity = LogIntegrity(
      keyFile: File('${file.path}/hmac.key'),
      warn: lines.add,
    );
    expect(integrity.generate(), isNull);
    expect(lines.single, contains('Cannot write'));
  });
}
