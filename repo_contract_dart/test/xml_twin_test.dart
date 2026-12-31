/// Runs the XML reader of Python on the same random texts.
@TestOn('linux')
library;

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/xml_tree.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

import 'samples.dart';
import 'twin.dart';

const String _driver = '''
import json, sys
import xml.etree.ElementTree as ET
A = "{http://schemas.android.com/apk/res/android}"
for text in json.load(sys.stdin):
    try:
        root = ET.fromstring(text)
        print(json.dumps([[e.get(A + "name"), e.get("name"),
          "".join(e.itertext())] for tag in ("activity", "action", "string")
          for e in root.iter(tag)]))
    except ET.ParseError as error:
        print(json.dumps(str(error)))
''';

const _strings =
    '<?xml version="1.0" encoding="utf-8"?>\n<!-- a - b -->\n<resources>\n'
    '<string name="a">x &amp; y &#39;z&#x41;</string>\n<string name=\'b\'>'
    'De<b>mo</b><!-- no --><![CDATA[<x>&]]></string>\n</resources>\n';

void main() {
  test('random texts are read alike', () async {
    final random = seeded();
    final root = scratch().path;
    final texts = [
      for (var i = 0; i < cases(4000); i++)
        mutated(
          random,
          [...manifestSamples, _strings, _strings, _strings],
          extra: [
            '<', '>', '&', '&lt;', '&nbsp;', '"', "'", '/', '/>', '=', '--', //
            'x:y', ' ', ']]>', '<!--', '-->', '<?', '?>', '&#0;', ':', 'ż',
          ],
          most: 3,
        ),
    ];
    // Python writes a name as `{space}name`, and a brace in the space confuses
    // it.
    texts.removeWhere((text) => RegExp('xmlns[^=]*="[^"]*}').hasMatch(text));
    final theirs = await python(_driver, texts);
    final wrong = <String>[];
    for (final (i, text) in texts.indexed) {
      put(root, 'a.xml', text);
      Object? mine;
      try {
        final tree = parseXml(PythonPath(root), 'a.xml');
        mine = [
          for (final tag in ['activity', 'action', 'string'])
            for (final element in tree.iter(tag))
              [
                element.android('name'),
                element.getAttribute('name'),
                element.innerText,
              ],
        ];
      } on ManifestError catch (error) {
        mine = error.message;
      }
      final other = theirs[i];
      if (mine is String && other is String) continue;
      if ('$mine' != '$other') wrong.add('$other\n  mine: $mine\n$text');
    }
    printOnFailure(wrong.take(6).join('\n=====\n'));
    expect(wrong.length, 0);
  });
}
