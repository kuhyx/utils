import 'dart:io';

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/drawing.dart';
import 'package:unified_design_system/src/picture.dart';
import 'package:unified_design_system/src/words.dart';

const Words _words = Words(
  'logo_check.py',
  '[-h] [--out OUT] svg',
  '''
Render the four logo legibility checks for one SVG into one PNG.

positional arguments:
  svg

options:
  -h, --help  show this help message and exit
  --out OUT
''',
  Arguments(
    options: {'--out': Option()},
    places: [(name: 'svg', kind: Kind.text, optional: false)],
  ),
);

/// Each picture of the check is shown at this size.
const int _panel = 128;

/// The size of a favicon, and of what is left of the mark at a glance.
const int _small = 16;
const int _gap = 8;

/// The mark as a favicon, in one colour, with its colours swapped, and blurred
/// as one sees it at a glance; side by side.
Future<Picture> checkSheet(String svg) async {
  const times = _panel ~/ _small;
  final panels = [
    (await drawn(svg, _small)).enlarged(times),
    await drawn(oneColour(svg), _panel),
    await drawn(inverted(svg), _panel),
    (await drawn(svg, _panel)).blurred.reduced(times).enlarged(times),
  ];
  final sheet = Picture(
    panels.length * (_panel + _gap) + _gap,
    _panel + 2 * _gap,
  );
  for (final (at, panel) in panels.indexed) {
    sheet.paste(panel, _gap + at * (_panel + _gap), _gap);
  }
  return sheet;
}

/// Draws the check of one SVG; gives the exit code.
Future<int> runLogoCheck(
  List<String> arguments, {
  StringSink? out,
  StringSink? err,
}) {
  final (said, warned) = (out ?? stdout, err ?? stderr);
  return _words.read(
    arguments,
    said,
    warned,
    (values) => guarded('logo_check', warned, () async {
      final svg = PythonPath(values['svg']! as String);
      if (!FileSystemEntity.isFileSync(svg.text)) {
        warned.writeln('logo_check: no such file: ${svg.text}');
        return 1;
      }
      final to = switch (values['--out']) {
        final String path => PythonPath(path),
        _ => svg.parent / '${svg.stem}-check.png',
      };
      int refused(String why) {
        warned.writeln('logo_check: cannot render ${svg.text}: $why');
        return 1;
      }

      try {
        (await checkSheet(readSource(svg.text))).save(to.text);
      } on NotDrawn catch (error) {
        return refused(error.message);
      } on NotXml catch (error) {
        return refused(error.message);
      }
      said.writeln(to.text);
      return 0;
    }),
  );
}
