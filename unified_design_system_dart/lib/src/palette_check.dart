import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/palette_map.dart';

/// Where the colours of each stack are, from the root of the repo.
const Map<String, String> paletteFiles = {
  'md': 'unified-design-system/DOCS-tokens.md',
  'css': 'web_ui/src/tokens.css',
  'dart': 'design_system/lib/src/tokens.dart',
  'tk': 'gatelock/gatelock/_theme.py',
};

/// Colours by the name that a stack gives them.
typedef Colours = Map<String, String>;

final RegExp _row = RegExp(r'^\|\s*`([a-z0-9-]+)`\s*\|\s*`(#[0-9A-Fa-f]{6})`');
final RegExp _property = RegExp(r'(--[a-z0-9-]+)\s*:\s*(#[0-9A-Fa-f]{6})\s*;');
final RegExp _constant = RegExp(
  r'static const Color (\w+) = Color\(0x[fF]{2}([0-9A-Fa-f]{6})\)',
);
final RegExp _alias = RegExp(r'static const Color (\w+) = (\w+);');
final RegExp _field = RegExp(
  r'^\s{4}(\w+):\s*str\s*=\s*"(#[0-9A-Fa-f]{6})"',
  multiLine: true,
);

Colours _found(Iterable<RegExpMatch> matches, {String after = ''}) => {
  for (final match in matches)
    '${match[1]}$after': '#${match[2]!.replaceFirst('#', '').toLowerCase()}',
};

/// The rows of the table in the prose.
Colours coloursOfMd(String text) => _found([
  for (final line in pythonSplitLines(text))
    ?_row.firstMatch(pythonStrip(line)),
]);

/// The custom properties; those of the light theme end with `@light`.
Colours coloursOfCss(String text) {
  final at = text.indexOf('prefers-color-scheme: light');
  if (at < 0) return _found(_property.allMatches(text));
  final rest = text.substring(at);
  final end = rest.indexOf('@media', 1);
  return {
    ..._found(_property.allMatches(text.substring(0, at))),
    ..._found(
      _property.allMatches(end < 0 ? rest : rest.substring(0, end)),
      after: '@light',
    ),
  };
}

/// The constants, and the names that stand for another one.
Colours coloursOfDart(String text) {
  final found = _found(_constant.allMatches(text));
  for (final match in _alias.allMatches(text)) {
    if (found[match[2]] case final colour?) found[match[1]!] = colour;
  }
  return found;
}

/// The fields of `LockPalette`.
Colours coloursOfTk(String text) {
  final start = text.indexOf('class LockPalette');
  if (start < 0) {
    throw const SourceMoved(
      'LockPalette not found in the file palette_check reads. It has moved; '
      'update LOCKCONFIG_PY rather than letting the tk stack go unchecked.',
    );
  }
  return _found(_field.allMatches(text.substring(start)));
}

/// One colour for a token in all stacks that have it.
List<Check> paletteAgreement(Map<String, Colours> sources) => [
  for (final (:canonical, :names, why: _) in palette)
    _agreement(canonical.padRight(14), names, sources),
];

Check _agreement(
  String label,
  List<String?> names,
  Map<String, Colours> sources,
) {
  final (seen, missing) = (<String, String>{}, <String>[]);
  for (final (at, stack) in paletteStacks.indexed) {
    final name = names[at];
    if (name == null) continue;
    final colour = sources[stack]![name];
    colour == null ? missing.add('$stack:$name') : seen[stack] = colour;
  }
  if (missing.isNotEmpty) {
    return (ok: false, why: '$label MISSING ${missing.join(', ')}');
  }
  if (seen.values.toSet().length > 1) {
    final each = sorted(seen.keys).map((stack) => '$stack=${seen[stack]}');
    return (ok: false, why: '$label DRIFT ${each.join(', ')}');
  }
  return (
    ok: true,
    why: '$label ${seen.values.first} across ${seen.length} stack(s)',
  );
}

/// No colour in a source without a row in the table.
List<Check> paletteCompleteness(Map<String, Colours> sources) => [
  for (final (at, stack) in paletteStacks.indexed)
    _completeness(stack.padRight(4), {
      for (final token in palette) token.names[at],
    }, sources[stack]!),
];

Check _completeness(String label, Set<String?> mapped, Colours table) {
  final extras = sorted([
    for (final name in table.keys)
      if (!mapped.contains(name) && !notColour.hasMatch(name)) name,
  ]);
  if (extras.isEmpty) {
    final count = table.length;
    return (ok: true, why: '$label all $count parsed token(s) accounted for');
  }
  return (
    ok: false,
    why:
        '$label defines unmapped colour(s): ${extras.join(', ')} '
        '-- add them to PALETTE (or declare an exemption)',
  );
}

/// Compares the colours of all stacks; gives the exit code.
Future<int> runPaletteCheck({
  Map<String, String>? environment,
  StringSink? out,
  StringSink? err,
}) => guarded('palette_check', err ?? stderr, () {
  final root = rootOf(environment ?? Platform.environment);
  final said = out ?? stdout;
  final texts = paletteFiles.map(
    (stack, path) => MapEntry(stack, readSource('$root/$path')),
  );
  final sources = {
    'md': coloursOfMd(texts['md']!),
    'css': coloursOfCss(texts['css']!),
    'dart': coloursOfDart(texts['dart']!),
    'tk': coloursOfTk(texts['tk']!),
  };
  final agreement = paletteAgreement(sources);
  final completeness = paletteCompleteness(sources);
  said.writeln('== agreement: one hex per token, across stacks ==');
  tell(agreement, said);
  said.writeln('\n== completeness: no unmapped colour in any source ==');
  tell(completeness, said);
  return summary([...agreement, ...completeness], said);
});
