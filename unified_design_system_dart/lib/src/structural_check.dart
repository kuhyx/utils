import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';
import 'package:unified_design_system/src/structural_map.dart';
import 'package:unified_design_system/src/structural_parse.dart';

/// Where the sizes and times are, from the root of the repo.
const Map<String, String> structuralFiles = {
  'md': 'unified-design-system/DOCS-tokens.md',
  'motion': 'unified-design-system/DOCS-motion.md',
  'css': 'web_ui/src/tokens.css',
  'dart': 'design_system/lib/src/tokens.dart',
  'tk': 'gatelock/gatelock/_theme.py',
};

final RegExp _number = RegExp(r'-?[0-9]*\.?[0-9]+');
final RegExp _spaces = RegExp('[$pythonSpaceClass]+');

/// [raw] in the one form in which all stacks write a value of that [kind].
String normalized(String kind, String raw) {
  if (kind == 'shadow') return pythonStrip(raw).replaceAll(_spaces, ' ');
  final numbers = [
    for (final match in _number.allMatches(raw))
      pythonGeneral(double.parse(match[0]!)),
  ];
  if (kind == 'ease') return numbers.join(',');
  return numbers.firstOrNull ?? (raw.contains('zero') ? '0' : pythonStrip(raw));
}

/// One value for a token in all stacks that have it.
List<Check> structuralAgreement(Map<String, Table> sources) => [
  for (final token in structuralTokens) _agreement(token, sources),
];

Check _agreement(StructuralToken token, Map<String, Table> sources) {
  final label = token.canonical.padRight(20);
  final kind = token.canonical.split('.').first;
  final (seen, missing) = (<String, String>{}, <String>[]);
  final names = {
    'md': token.canonical,
    for (final (at, stack) in structuralStacks.indexed) stack: token.names[at],
  };
  for (final MapEntry(key: stack, value: name) in names.entries) {
    if (name == null) continue;
    final raw = sources[stack]![name];
    raw == null
        ? missing.add('$stack:$name (${structuralFiles[stack]})')
        : seen[stack] = normalized(kind, raw);
  }
  if (missing.isNotEmpty) {
    return (ok: false, why: '$label MISSING ${missing.join(', ')}');
  }
  if (seen.values.toSet().length > 1) {
    final each = seen.entries.map((one) => '${one.key}=${one.value}');
    final files = seen.keys.map((stack) => structuralFiles[stack]);
    return (
      ok: false,
      why: '$label DRIFT ${each.join(', ')}  [${files.join(', ')}]',
    );
  }
  return (ok: true, why: '$label ${seen.values.first} x${seen.length}');
}

/// No name in a source without a row or a reason, and no reason for a name
/// that is gone.
List<Check> structuralCompleteness(Map<String, Table> sources) => [
  ..._completeness('md', {
    for (final token in structuralTokens) token.canonical,
  }, sources),
  for (final (at, stack) in structuralStacks.indexed)
    ..._completeness(stack, {
      for (final token in structuralTokens) token.names[at],
    }, sources),
];

List<Check> _completeness(
  String stack,
  Set<String?> mapped,
  Map<String, Table> sources,
) {
  final (label, table) = (stack.padRight(4), sources[stack]!);
  final free = exempt[stack] ?? const {};
  final extras = sorted([
    for (final name in table.keys)
      if (!mapped.contains(name) && !free.containsKey(name)) name,
  ]);
  final stale = sorted(free.keys.where((name) => !table.containsKey(name)));
  return [
    if (extras.isNotEmpty)
      (
        ok: false,
        why:
            '$label defines unmapped name(s): ${extras.join(', ')} '
            '-- add to TOKENS or EXEMPT',
      ),
    if (stale.isNotEmpty)
      (ok: false, why: '$label stale exemption(s): ${stale.join(', ')}'),
    if (extras.isEmpty && stale.isEmpty)
      (
        ok: true,
        why: '$label all ${table.length} parsed name(s) accounted for',
      ),
  ];
}

/// Compares sizes, shadows and motion of all stacks; gives the exit code.
Future<int> runStructuralCheck({
  Map<String, String>? environment,
  StringSink? out,
  StringSink? err,
}) => guarded('structural_check', err ?? stderr, () {
  final root = rootOf(environment ?? Platform.environment);
  final said = out ?? stdout;
  String read(String key) => readSource('$root/${structuralFiles[key]}');
  final sources = {
    'md': {...tokensOfMd(read('md')), ...motionOfMd(read('motion'))},
    'css': tableOfCss(read('css')),
    'dart': tableOfDart(read('dart')),
    'tk': tableOfTk(read('tk')),
  };
  final checks = [
    ...structuralAgreement(sources),
    ...structuralCompleteness(sources),
  ];
  tell(checks, said);
  return summary(checks, said);
});
