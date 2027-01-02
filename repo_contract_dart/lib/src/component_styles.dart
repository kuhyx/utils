import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/component_css.dart';
import 'package:repo_contract/src/component_dart.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/git.dart';
import 'package:repo_contract/src/looks.dart';
import 'package:repo_contract/src/utils_root.dart';

/// The first releases that hold WCAG 2.2 level AAA with no pill and no button in red, green or on a photo
/// (kuhy, 2027-01-02).
const Map<String, List<int>> _since = {
  'design_system': [0, 16, 0],
  'web_ui': [0, 17, 0],
};
const String _doc = 'utils/unified-design-system/DOCS-components.md';
const int _shown = 12;
const String _copy = 'ui.css';

/// ui.css is these four in this order. A repo that caps the size of a file
/// copies them.
const List<String> _pieces = [
  'tokens.css', 'components-controls.css', 'components-content.css', //
  'components-surfaces.css',
];

/// The files of a copy that are not ui.css; one from before [_since] is
/// too old.
const Set<String> _old = {..._pieces, 'components.css'};

/// archive: put away, nobody opens it. The others hold pages that no app
/// shows: saved government pages, and pages that a model under test wrote.
const Set<String> notApps = {
  'archive', 'mkidn-granty', 'omniroute-tetris-test', //
};

/// Sites for other people that keep their own look (kuhy, 2026-12-31: do not
/// touch them, he had the shared parts taken out again). design-gallery has the
/// same list. Every other rule still reads them.
const Set<String> _handsOff = {'kaliszpsycholog-site', 'teatr-pw'};

/// Folders of tools, packages, tests and built pages; each hidden folder too.
final RegExp _skip = pythonRegExp(
  r'\.|dist(?:[-.]|$)|(?:node_modules|site-packages|vendor|venv|build|coverage'
  r'|audit|tests?|e2e|fixtures|pdfjs|addons)$',
);

/// The picture of a form that a bank made: kuhy finds the ring of the real
/// page by it.
const String _copiedForm = 'mbank_form_mock.dart';

/// The kinds of a style sheet.
const List<String> sheetKinds = ['.css', '.scss'];

/// The kinds of a page or a part of one.
const List<String> pageKinds = [
  '.astro', '.svelte', '.vue', '.html', '.tsx', '.jsx', //
];
final RegExp framework = pythonRegExp(
  r'"(?:astro|svelte|react|preact|vue|solid-js|@angular/core)"\s*:',
);
final RegExp _linked = pythonRegExp(
  r'(?<![\w-])(?:ui|components-surfaces)\.css',
);
final RegExp _module = pythonRegExp(r'''<script[^>]*\btype=[\"']module''');

/// The page that starts a Flutter app or a Godot game: a frame, not a screen.
final RegExp framePage = pythonRegExp(r'flutter(?:_bootstrap)?\.js|\$GODOT_');
final RegExp _markup = pythonRegExp(
  r'<(script|style)\b.*?</\1>|<!--.*?-->|<[^>]*>',
  dotAll: true,
);

/// What starts a Flutter app: called, or given on as a value. A lock window
/// starts with runLock of gatelock_window.
final RegExp startsApp = pythonRegExp(
  r'(?<!\w)(?:runLock|runApp\w*)(?=\s*[(,;})])',
);

typedef _Found = (PythonPath, int, String);

bool _isIn(PythonPath path, PythonPath home) => home.text.endsWith('/')
    ? path.text.startsWith(home.text)
    : path.text.startsWith('${home.text}/');

/// Each file of the repo, but not the two packages that hold the parts.
List<PythonPath> trackedFiles(PythonPath repo) {
  final names = gitOutput(repo, ['ls-files', '-z']).split('\x00');
  return [
    for (final name in names)
      if (name.isNotEmpty)
        if (PythonPath(name).parts case final parts
            when !parts.contains('design_system') &&
                !parts.contains('web_ui') &&
                isFile(repo / name))
          repo / name,
  ];
}

/// Whether the repo wrote this file for a screen. A page in docs is a text
/// about the app.
bool isOwnFile(PythonPath name) {
  final folders = name.parts..removeLast();
  return !folders.any((folder) => _skip.matchAsPrefix(folder) != null) &&
      !(folders.contains('docs') &&
          const {'.html', '.css'}.contains(name.suffix));
}

/// The [files] in [home] whose names end in one of [suffixes].
List<PythonPath> filesWithin(
  List<PythonPath> files,
  PythonPath home,
  List<String> suffixes,
) => [
  for (final path in files)
    if (_isIn(path, home) && suffixes.any(path.name.endsWith)) path,
];

/// Whether every pin of the library is new enough; the oldest counts, an
/// override wins over the pin.
bool _pinned(PythonPath manifest, String name) {
  final pins = pythonRegExp(
    r'^(?!\s*#).*'
    '$name'
    r'-v(\d+)\.(\d+)\.(\d+)',
    multiLine: true,
  ).allMatches(readText(manifest)).toList();
  return pins.isNotEmpty &&
      pins.every(
        (pin) => _isNew(name, [
          for (var part = 1; part <= 3; part++) int.tryParse(pin[part]!),
        ]),
      );
}

/// Whether this version of the library is [_since] or newer.
bool _isNew(String name, List<int?> version) {
  for (final (part, least) in _since[name]!.indexed) {
    final own = version[part] ?? least;
    if (own != least) return own > least;
  }
  return true;
}

String _newer(String name) => '$name ${_since[name]!.join('.')} or newer';

Set<_Found> _web(List<PythonPath> files, PythonPath home) {
  final texts = {
    for (final path in filesWithin(files, home, pageKinds))
      path: readText(path),
  };
  final beside = {for (final text in texts.values) ...companions(text)};
  return {
    for (final MapEntry(key: path, value: text) in texts.entries)
      for (final (line, kind) in pageLooks(text, beside)) (path, line, kind),
    for (final path in filesWithin(files, home, sheetKinds))
      if (path.name != _copy && !_old.contains(path.name))
        for (final (line, kind) in cssLooks(readText(path), beside))
          (path, line, kind),
  };
}

Iterable<_Found> _code(List<PythonPath> files, PythonPath app) => [
  for (final path in filesWithin(files, app / 'lib', ['.dart']))
    for (final (line, kind) in dartLooks(readText(path)))
      if (path.name != _copiedForm || !kind.contains('radio'))
        (path, line, kind),
];

/// Whether this ui.css, or the four files it is made of, is one release: not
/// old, not edited.
bool _isRelease(PythonPath copy) {
  final names = _pieces.contains(copy.name) ? _pieces : [copy.name];
  final whole = [
    for (final name in names)
      if (isFile(copy.parent / name))
        ...File((copy.parent / name).text).readAsBytesSync(),
  ];
  final released = jsonDecode(readText(utilsRoot / 'web_ui/released.json'));
  final digest = '${sha256.convert(whole)}';
  return (released as Map<String, dynamic>).entries.any(
    (entry) =>
        entry.value == digest &&
        _isNew('web_ui', [...entry.key.split('.').map(int.tryParse)]),
  );
}

/// Each app, page project and page that does not take the shared parts.
List<(PythonPath, String)> _offTheParts(
  List<PythonPath> files,
  List<PythonPath> apps,
  List<PythonPath> sites,
  List<PythonPath> copies,
) {
  final projects = [
    for (final path in files)
      if (path.name == 'package.json' &&
          framework.hasMatch(readText(path)) &&
          filesWithin(files, path.parent, pageKinds).isNotEmpty)
        path.parent,
  ];
  bool draws(PythonPath page) {
    final text = readText(page);
    final at = text.indexOf('<body');
    return at >= 0 &&
        pythonStrip(text.substring(at).replaceAll(_markup, '')).isNotEmpty &&
        !_linked.hasMatch(text) &&
        !(copies.isNotEmpty && _module.hasMatch(text)) &&
        !framePage.hasMatch(text);
  }

  return [
    for (final app in apps)
      if (!_pinned(app / 'pubspec.yaml', 'design_system') &&
          filesWithin(files, app / 'lib', [
            '.dart',
          ]).any((path) => startsApp.hasMatch(readText(path))))
        (app / 'pubspec.yaml', 'a Flutter app pins ${_newer('design_system')}'),
    for (final copy in copies)
      if (!_isRelease(copy))
        (copy, 'an old or edited copy; take utils/web_ui/dist/ui.css'),
    for (final home in projects)
      if (!sites.contains(home) && !copies.any((copy) => _isIn(copy, home)))
        (home / 'package.json', 'a site pins ${_newer('web_ui')}'),
    for (final page in files)
      if (page.suffix == '.html' &&
          !sites.any((home) => _isIn(page, home)) &&
          !projects.any((home) => _isIn(page, home)) &&
          draws(page))
        (page, 'a page takes the shared CSS, ${_newer('web_ui')}'),
  ];
}

/// One problem that lists the local looks of [repo], and one per app off the
/// shared parts.
///
/// "ALL EXISTING AND NEW apps use ONLY components that we just defined" (kuhy,
/// 2026-12-25). The parts are in unified-design-system/DOCS-components.md. No
/// comment turns this off: a part that is missing goes into design_system or
/// web_ui first. Each app pins [_since] or newer, the first releases
/// that hold WCAG 2.2 level AAA.
List<String> styleProblems(PythonPath repo) {
  final name = mainCheckoutName(repo);
  if (notApps.contains(name) || _handsOff.contains(name)) return [];
  String own(PythonPath path) => path.relativeTo(repo)!.text;
  final tracked = trackedFiles(repo);
  final copies = [
    for (final path in tracked)
      if (path.name == _copy || _old.contains(path.name)) path,
  ];
  final files = [
    for (final path in tracked)
      if (isOwnFile(path.relativeTo(repo)!)) path,
  ];
  final apps = [
    for (final path in files)
      if (path.name == 'pubspec.yaml') path.parent,
  ];
  final sites = [
    for (final path in files)
      if (path.name == 'package.json' && _pinned(path, 'web_ui')) path.parent,
  ];
  final looks =
      {
        for (final app in apps) ..._code(files, app),
        ..._web(files, repo),
      }.toList()..sort((a, b) {
        final order = a.$1.compareTo(b.$1);
        if (order != 0) return order;
        return sortedLooks([(b.$2, b.$3), (a.$2, a.$3)]).first == (a.$2, a.$3)
            ? -1
            : 1;
      });
  final lines = [
    for (final (path, line, kind) in looks) '${own(path)}:$line: $kind',
  ];
  return [
    for (final (path, text) in _offTheParts(files, apps, sites, copies))
      '${own(path)}: $text ($_doc)',
    if (lines.isNotEmpty)
      [
        '${lines.length} looks of its own; $_doc has the shared part:',
        ...lines.take(_shown),
        if (lines.length > _shown) '... and ${lines.length - _shown} more',
      ].join('\n    '),
  ];
}
