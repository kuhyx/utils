import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';

/// What a source says, by the name it gives each value.
typedef Table = Map<String, String>;

Never _moved(String what) => throw SourceMoved('structural_check: $what');

/// What is under the heading `## <header>`, up to the next one.
String sectionOf(String text, String header) {
  final found = pythonRegExp(
    '^## $header.*?\$(.*?)(?=^## |\\Z)',
    multiLine: true,
    dotAll: true,
  ).firstMatch(text);
  return found?[1] ??
      _moved("section '## $header' not found; the freeze was renamed or moved");
}

final RegExp _steps = pythonRegExp(r'`([^`\n]*·[^`\n]*)`');
final RegExp _step = pythonRegExp(r'(\w+) (\d+)');
final RegExp _radius = pythonRegExp(r'`(\w+) (\d+)`');
final RegExp _size = pythonRegExp(
  r'^\|\s*`(\w+)`\s*\|\s*(\d+)\s*\|',
  multiLine: true,
);
final RegExp _level = pythonRegExp(r'Level (\d)[^`\n]*`([^`\n]+)`');
final RegExp _motion = pythonRegExp(
  r'^\|\s*`(\w+)`\s*\|\s*`([^`]+)`',
  multiLine: true,
);

Table _rows(String kind, RegExp row, String text) => {
  for (final match in row.allMatches(text)) '$kind.${match[1]}': match[2]!,
};

/// Spacing, radius, type and shadow of `DOCS-tokens.md`.
Table tokensOfMd(String text) => {
  ..._rows(
    'space',
    _step,
    _steps.firstMatch(sectionOf(text, 'Spacing scale'))?[1] ?? '',
  ),
  ..._rows('radius', _radius, sectionOf(text, 'Corner radius scale')),
  ..._rows('text', _size, sectionOf(text, 'Typography scale')),
  ..._rows('shadow', _level, sectionOf(text, 'Shadow policy')),
};

/// Durations and easing of `DOCS-motion.md`.
Table motionOfMd(String text) => {
  ..._rows('duration', _motion, sectionOf(text, 'Duration')),
  ..._rows('ease', _motion, sectionOf(text, 'Easing')),
};

final RegExp _comment = pythonRegExp(r'/\*.*?\*/', dotAll: true);
final RegExp _property = pythonRegExp(
  '(--(?:space|radius|text|shadow|duration|ease|tracking|font|measure)'
  r'[a-z0-9-]*)\s*:\s*([^;]+);',
);

/// The custom properties of `tokens.css` above the first `@media`: what comes
/// after it replaces them for one theme or for less motion.
Table tableOfCss(String text) {
  final plain = text.replaceAll(_comment, '');
  final cut = plain.indexOf('@media');
  if (cut < 0) {
    _moved('tokens.css has no @media block; cannot find the end of :root');
  }
  return {
    for (final match in _property.allMatches(plain.substring(0, cut)))
      // `--text` and `--text-muted` are colours.
      if (pythonStrip(match[2]!) case final value when !value.startsWith('#'))
        match[1]!: value,
  };
}

/// `Class.member` and value for each [member] in the classes that [opener]
/// starts.
Table _members(String text, RegExp opener, RegExp member) {
  final starts = opener.allMatches(text).toList();
  return {
    for (final (at, start) in starts.indexed)
      for (final match in member.allMatches(
        text.substring(
          start.end,
          at + 1 < starts.length ? starts[at + 1].start : text.length,
        ),
      ))
        '${start[1]}.${match[1]}': pythonStrip(match[2]!),
  };
}

final RegExp _dartClass = pythonRegExp(
  r'^abstract final class (\w+)',
  multiLine: true,
);
final RegExp _dartMember = pythonRegExp(
  r'static const (?:double|Duration|Curve) (\w+) = ([^;]+);',
);

/// The sizes, times and curves of `tokens.dart`.
Table tableOfDart(String text) {
  final found = _members(text, _dartClass, _dartMember);
  if (found.isEmpty) {
    _moved('tokens.dart has no double/Duration/Curve constants');
  }
  return found;
}

final RegExp _tkClass = pythonRegExp(r'^class (\w+)', multiLine: true);
final RegExp _tkField = pythonRegExp(
  r'^ {4}(\w+):\s*int\s*=\s*(\d+)',
  multiLine: true,
);

/// The whole numbers of the dataclasses in `_theme.py`.
Table tableOfTk(String text) {
  final found = _members(text, _tkClass, _tkField);
  if (found.isEmpty) {
    _moved('_theme.py has no int fields; the scales moved out of it');
  }
  return found;
}
