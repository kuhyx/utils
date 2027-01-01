import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/component_styles.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/git.dart';
import 'package:repo_contract/src/looks.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/site_app.dart';
import 'package:repo_contract/src/web.dart';

const String _table = 'wcag';
const String _doc = 'utils/wcag_dart/CLAUDE.md';
const int _shown = 12;

/// "Except for not mine repos like cleanup plate and kaliszpsycholog.pl" (kuhy,
/// 2027-01-01).
const Set<String> _notHis = {'cleanup-plate', 'kaliszpsycholog-site'};

/// The inside of a tag; the > of an arrow function does not end it.
const String _in = '(?:[^>]|(?<==)>)*';
const String _spread = r'\{\.\.\.';

typedef _Rule = (RegExp, String);

final List<_Rule> _page = [
  (
    pythonRegExp('<html\\b(?!$_in(?:\\blang\\b|$_spread))$_in>'),
    '<html> has no lang',
  ),
  (
    pythonRegExp('<img\\b(?!$_in(?:\\balt\\b|$_spread))$_in>'),
    'an <img> has no alt (alt="" when it only decorates)',
  ),
  (
    pythonRegExp('<iframe\\b(?!$_in(?:\\btitle\\b|$_spread))$_in>'),
    'an <iframe> has no title',
  ),
  (
    pythonRegExp(r'user-scalable\s*=\s*(?:no|0)|maximum-scale\s*='),
    'the viewport stops zoom',
  ),
  (
    pythonRegExp(
      '<meta\\b(?=[^>]*http-equiv=["\']?refresh)'
      '(?![^>]*content=["\']?0\\s*[;"\'])[^>]*>',
    ),
    'a page that reloads or moves on by itself',
  ),
  (
    pythonRegExp('\\btab[iI]ndex=["\'{]*[1-9]'),
    'a tabindex above 0 breaks the order of the keys',
  ),
  (pythonRegExp(r'<(?:marquee|blink)\b'), 'text that moves by itself'),
  (pythonRegExp(r'(?<![\w-])outline-none\b'), _noRing),
];
const String _noRing = 'the focus ring is switched off';
final _Rule _justified = (
  pythonRegExp(r'text-align\s*:\s*justify'),
  'justified text',
);
final RegExp _ring = pythonRegExp(
  r'(?<![\w-])outline(?:-style|-width)?\s*:\s*(?:none|0)(?![\w.])',
);
final List<_Rule> _code = [
  (
    pythonRegExp(r'TextScaler\.noScaling'),
    "text that does not grow with the phone's text size",
  ),
  (pythonRegExp(r'TextAlign\.justify'), 'justified text'),
  (pythonRegExp(r'MaterialTapTargetSize\.shrinkWrap'), 'a target under 44 px'),
  (
    pythonRegExp(
      r'AppPalette\.(?:accent|info|success|warning|danger)\b'
      r'|AppPillTone\.\w+\.color\b',
    ),
    'a colour of the dark theme; take Theme.of(context).colorScheme or '
        'context.statusColors',
  ),
];
final RegExp _ok = pythonRegExp(r'wcag-ok:\s*\w');
final RegExp _comment = pythonRegExp(r'\s*//');
final RegExp _measured = pythonRegExp(r'\bexpectWcagAaa\(');

/// Whether the style rule around [at] also holds for a part the keyboard is
/// on.
bool _bare(String text, int at) {
  final open = text.substring(0, at).lastIndexOf('{');
  final head = text.substring(0, open < 0 ? 0 : open);
  final start = head.lastIndexOf(RegExp('[{};]')) + 1;
  return !head.substring(start).contains(':not(:focus-visible)');
}

/// Each line of a page, a sheet or Dart code that breaks a rule, and which.
List<Look> wcagFaults(String suffix, String text) {
  final isCode = suffix == '.dart';
  final rules = isCode
      ? _code
      : [if (pageKinds.contains(suffix)) ..._page, _justified];
  final line = lineCounter(text);
  final lines = text.split('\n');
  final found = [
    for (final (rule, kind) in rules)
      for (final match in rule.allMatches(text)) (line(match.start), kind),
    if (!isCode)
      for (final match in _ring.allMatches(text))
        if (_bare(text, match.start)) (line(match.start), _noRing),
  ];
  return sortedLooks({
    for (final (at, kind) in found)
      if (!(isCode && _comment.matchAsPrefix(lines[at - 1]) != null) &&
          !_ok.hasMatch(lines[at - 1]) &&
          !(at > 1 && _ok.hasMatch(lines[at - 2])))
        (at, kind),
  });
}

/// Each Flutter app with no test that measures a screen.
List<String> _unmeasuredApps(
  List<PythonPath> files,
  List<PythonPath> tracked,
  PythonPath repo,
) => [
  for (final pubspec in files)
    if (pubspec.name == 'pubspec.yaml')
      if (pubspec.parent case final app
          when filesWithin(files, app / 'lib', [
                '.dart',
              ]).any((path) => startsApp.hasMatch(readText(path))) &&
              // Not `git ls-files` in the folder of the app: a commit sets
              // GIT_DIR, and then that folder is the root.
              !filesWithin(tracked, app / 'test', [
                '.dart',
              ]).any((path) => _measured.hasMatch(readText(path))))
        [
          '${pubspec.relativeTo(repo)}: no test calls expectWcagAaa',
          '(package:design_system/testing.dart; $_doc)',
        ].join(' '),
];

/// One problem when the repo has pages and no browser looks at them.
List<String> _unmeasuredPages(List<PythonPath> files, PythonPath repo) {
  final pages = [
    for (final path in files)
      if (pageKinds.contains(path.suffix) &&
          !framePage.hasMatch(readText(path)))
        path,
  ];
  final Map<String, Object?> own;
  final AgentReady? web;
  final SiteConfig? site;
  try {
    final table = readConfig(repo)?[_table];
    own = table is Map<String, Object?> ? table : const {};
    if (own.containsKey('skip')) {
      final reason = own['skip'];
      return [
        if (reason is! String || pythonStrip(reason).isEmpty)
          '$configName: [$_table] skip must say why',
      ];
    }
    web = loadAgentReady(repo);
    site = loadSiteConfig(repo);
  } on ConfigError {
    return []; // the rule that owns the table says what is wrong in it
  }
  final isTold =
      own.containsKey('dist') ||
      own.containsKey('url') ||
      (web != null && web.mode != 'skip') ||
      (site?.apps.isNotEmpty ?? false);
  if (pages.isEmpty) return [];
  if (!isTold) {
    final first = (pages.toList()..sort((a, b) => a.compareTo(b))).first;
    final said =
        '${first.relativeTo(repo)}: pages that no browser checks; say in '
        '$configName [$_table] where they are ($_doc)';
    return [said];
  }
  const unwired =
      'its pages are not checked at a commit: $agentReadyShim or its hook is '
      'missing ($_doc)';
  return [
    if (!isFile(repo / agentReadyShim) || !hasAgentReadyHook(repo)) unwired,
  ];
}

/// What breaks WCAG 2.2 level AAA in the files of [repo], and what nobody
/// measures.
///
/// "ALL future and continuing websites MUST follow those standards" (kuhy,
/// 2027-01-01). The measured half is the wcag_dart package for pages and
/// `expectWcagAaa` of design_system for Flutter. A line that is right as it is
/// says so, on it or above it: `wcag-ok: the reason`.
List<String> wcagProblems(PythonPath repo) {
  final name = mainCheckoutName(repo);
  if (notApps.contains(name) || _notHis.contains(name)) return [];
  final tracked = trackedFiles(repo);
  final files = [
    for (final path in tracked)
      if (isOwnFile(path.relativeTo(repo)!)) path,
  ];
  final looked = {
    for (final app in files)
      if (app.name == 'pubspec.yaml')
        ...filesWithin(files, app.parent / 'lib', ['.dart']),
    ...filesWithin(files, repo, [...pageKinds, ...sheetKinds]),
  }.toList()..sort((a, b) => a.compareTo(b));
  final lines = [
    for (final path in looked)
      for (final (line, kind) in wcagFaults(path.suffix, readText(path)))
        '${path.relativeTo(repo)}:$line: $kind',
  ];
  return [
    ..._unmeasuredApps(files, tracked, repo),
    ..._unmeasuredPages(files, repo),
    if (lines.isNotEmpty)
      [
        '${lines.length} faults under WCAG 2.2 AAA; $_doc:',
        ...lines.take(_shown),
        if (lines.length > _shown) '... and ${lines.length - _shown} more',
      ].join('\n    '),
  ];
}
