import 'dart:io';

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/drawing.dart';
import 'package:unified_design_system/src/picture.dart';
import 'package:unified_design_system/src/words.dart';
import 'package:xml/xml.dart';

const Words _words = Words(
  'make_logo_sheet.py',
  '[-h] [--dir DIR] [--out OUT]',
  '''
Build the logo contact sheet from the candidate SVGs in ``logo/``.

options:
  -h, --help  show this help message and exit
  --dir DIR
  --out OUT
''',
  Arguments(options: {'--dir': Option(), '--out': Option()}),
);

const String _stroke = '40';
const String _viewBox = '0 0 512 512';
const List<int> _sizes = [512, 64, 16];
const int _cell = 512;
const int _gap = 32;
const Set<String> _bannedTags = {
  'linearGradient',
  'radialGradient',
  'filter',
  'text',
  'tspan',
  'textPath',
  'font',
  'font-face',
  'style',
  'image',
  'pattern',
  'mask',
  'foreignObject',
};
const Set<String> _bannedAttributes = {
  'filter',
  'style',
  'font-family',
  'font',
  'class',
};
final Set<String> _paints = {ink.toLowerCase(), accent.toLowerCase(), 'none'};
final RegExp _strokeWidth = RegExp('stroke-width="([^"]+)"');

/// Why [svg] is not a flat logo; empty if it is one.
List<String> problemsOf(String svg) {
  final XmlElement root;
  try {
    root = rootOfSvg(svg);
  } on NotXml catch (error) {
    return ['not XML: ${error.message}'];
  }
  final all = [root, ...root.descendantElements];
  final widths = {
    for (final match in _strokeWidth.allMatches(svg))
      if (match[1] != _stroke) match[1]!,
  };
  return [
    if (root.getAttribute('viewBox') != _viewBox) "viewBox must be '$_viewBox'",
    if (!all.any((element) => element.getAttribute('id') == 'field'))
      'no id="field" background',
    for (final element in all) ..._problemsIn(element),
    if (widths.isNotEmpty)
      'stroke-width ${pythonStrOf(sorted(widths))} is not $_stroke',
  ];
}

Iterable<String> _problemsIn(XmlElement element) sync* {
  final tag = element.name.local;
  if (_bannedTags.contains(tag)) yield 'banned element <$tag>';
  for (final attribute in element.attributes) {
    final name = attribute.name.local;
    if (attribute.name.prefix == 'xmlns') continue;
    if (_bannedAttributes.contains(name)) {
      yield 'banned attribute $name on <$tag>';
    }
    if ((name == 'fill' || name == 'stroke') &&
        !_paints.contains(attribute.value.toLowerCase())) {
      yield '$name=${pythonReprOf(attribute.value)} on <$tag> '
          'is not ink or accent';
    }
  }
}

/// Every one of [svgs] in a row of its own: in colour, in one colour and
/// swapped, each in three sizes.
Future<Picture> contactSheet(List<String> svgs) async {
  const columns = 9;
  final sheet = Picture(
    columns * (_cell + _gap) + _gap,
    svgs.length * (_cell + _gap) + _gap,
  );
  for (final (row, svg) in svgs.indexed) {
    final pictures = await Future.wait([
      for (final text in [svg, oneColour(svg), inverted(svg)])
        for (final size in _sizes) drawn(text, size),
    ]);
    for (final (column, picture) in pictures.indexed) {
      final inset = _gap + (_cell - picture.width) ~/ 2;
      sheet.paste(
        picture,
        column * (_cell + _gap) + inset,
        row * (_cell + _gap) + inset,
      );
    }
  }
  return sheet;
}

List<PythonPath> _candidates(String folder) {
  if (!FileSystemEntity.isDirectorySync(folder)) return const [];
  return [
    for (final entry in Directory(folder).listSync(followLinks: false))
      if (entry.path.endsWith('.svg')) PythonPath(entry.path),
  ]..sort((a, b) => a.compareTo(b));
}

/// Checks the logos of a folder and draws the sheet; gives the exit code.
Future<int> runMakeLogoSheet(
  List<String> arguments, {
  Map<String, String>? environment,
  StringSink? out,
  StringSink? err,
}) {
  final (said, warned) = (out ?? stdout, err ?? stderr);
  void warn(String why) => warned.writeln('make_logo_sheet: $why');
  return _words.read(
    arguments,
    said,
    warned,
    (values) => guarded('make_logo_sheet', warned, () async {
      final design = designFolderOf(environment ?? Platform.environment);
      final folder = PythonPath(values['--dir'] as String? ?? '$design/logo');
      final files = _candidates(folder.text);
      if (files.isEmpty) {
        warn('no SVGs in ${folder.text}');
        return 1;
      }
      final svgs = [for (final file in files) readSource(file.text)];
      final bad = [
        for (final (at, svg) in svgs.indexed)
          for (final problem in problemsOf(svg)) '${files[at].name}: $problem',
      ];
      if (bad.isNotEmpty) {
        bad.forEach(warn);
        return 1;
      }
      final to = switch (values['--out']) {
        final String path => PythonPath(path),
        _ => folder / 'contact-sheet.png',
      };
      try {
        (await contactSheet(svgs)).save(to.text);
      } on NotDrawn catch (error) {
        warn('cannot render: ${error.message}');
        return 1;
      }
      said.writeln(to.text);
      return 0;
    }),
  );
}
