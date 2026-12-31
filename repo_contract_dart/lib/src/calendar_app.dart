import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/git.dart';
import 'package:repo_contract/src/repo_config.dart';

const List<String> _code = [
  '*.dart', '*.kt', '*.java', '*.ts', '*.tsx', '*.js', '*.mjs', //
  '*.svelte', '*.astro', '*pubspec.yaml',
];
final RegExp _tests = RegExp(
  r'^(?:tests?|e2e|fixtures|node_modules|vendor|build|dist)$',
);
const String _s = '[$pythonSpaceClass]';
const String _w = '[$pythonWordClass]';

/// A letter in brackets keeps the rule from finding its own source.
final RegExp _others = RegExp(
  'calendar\\.google\\.com(?:[\'"]$_s*,$_s*[\'"])?/calendar/'
  r'(?:u/\p{Nd}+/)?(?:render|r/eventedit)'
  '|(?<!$_w)(?:[C]alendarContract|[c]om\\.google\\.android\\.calendar'
  '|[a]dd_2_calendar|[d]evice_calendar)(?!$_w)',
  unicode: true,
);

/// The files of [repo] that send events to a calendar that is not kuhy's own
/// app (kuhy, 2026-12-26: "ALL my existing AND future apps should use MY own
/// calendar app to add events").
///
/// The way there is the package `calendar_handoff` in this repo. Tests may name
/// another one; a repo with a reason has `[calendar] skip = "<reason>"`.
List<String> calendarProblems(PythonPath repo) {
  if (mainCheckoutName(repo) == 'google-calendar-client' ||
      tableSkip(repo, 'calendar') != null) {
    return [];
  }
  final found = <String>[];
  for (final name in gitOutput(repo, [
    'ls-files', '-z', '--', ..._code, //
  ]).split('\x00')) {
    if (name.isEmpty || PythonPath(name).parent.parts.any(_tests.hasMatch)) {
      continue;
    }
    if (_others.firstMatch(readText(repo / name)) case final other?) {
      found.add(
        "$name: ${other[0]} is another calendar; events go to kuhy's own app"
        ' through calendar_handoff (utils/calendar_handoff/README.md)',
      );
    }
  }
  return found;
}
