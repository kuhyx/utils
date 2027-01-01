import 'dart:io';

import 'package:dep_freshness/src/discover.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

void main() {
  test('a peer that is also a dev dependency has two lines (c1624e2d)', () {
    final dir = Directory.systemTemp.createTempSync('sections');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/package.json')
      ..writeAsStringSync('''
{
  "peerDependencies": {
    "eslint": "10.16.0"
  },
  "devDependencies": {
    "@types/node": "26.6.11",

    "eslint": "10.16.0"
  }
}
''');
    expect(
      [for (final d in parseManifest(PythonPath(file.path))) (d.name, d.line)],
      [('@types/node', 6), ('eslint', 8), ('eslint', 3)],
    );
  });
}
