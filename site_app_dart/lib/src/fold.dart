import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/tools.dart';

/// How many packed bytes of a page the server sends before it waits for the
/// browser: 14,480, and the headers want some of it.
const int budget = 13500;

/// The storage sandbox, at the root of each app.
const String shimName = '_sandbox.js';

RegExp _tag(String pattern) => pythonRegExp(pattern, ignoreCase: true);

final RegExp _base = _tag(r'''<base\b[^>]*\bhref=["']?([^"'\s>]+)''');
final RegExp _sheet = _tag(
  r'''<link\b(?=[^>]*\brel=["']?stylesheet\b)[^>]*>''',
);
final RegExp _script = _tag(r'<script\b(?=[^>]*\ssrc=)[^>]*>\s*</script>');
final RegExp _inline = _tag(
  r'<script(?![^>]*\ssrc=)'
  r'''(?![^>]*\stype=["']?(?!text/javascript))[^>]*>''',
);
final RegExp _picture = _tag(r'''<img\b[^>]*\ssrc=["'][^"']+\.svg["'][^>]*>''');
final RegExp _module = _tag(r'''\stype=["']?module\b''');
final RegExp _late = _tag(r'\s(?:async|defer)\b');
final RegExp _link = _tag(r'''\s(?:src|href)=["']?([^"'\s>]+)["']?''');
final RegExp _media = _tag(r'''\smedia=(?:"[^"]*"|'[^']*'|[^\s>]+)''');
final RegExp _bodyEnd = _tag(r'</body\s*>');
final RegExp _ownPlace = _tag(r'''url\((?!\s*["']?(?:data:|/|#))|@import''');
final RegExp _commentLine = pythonRegExp(r'^\s*//.*\n', multiLine: true);
final RegExp _elsewhere = RegExp('/|[a-z]+:');
final RegExp _closing = _tag('<(/script|!--)');
final RegExp _plainInUrl = RegExp(r"[A-Za-z0-9_.~ ='/:;,()!*@$-]");

typedef _Change = String Function(String page);

/// The bytes that [text] takes on the wire.
Future<int> packed(String text) async {
  final said = await ask('brotli', [
    '-q', '11', '-c', //
  ], input: utf8.encode(text));
  if (said.code != 0) throw Refused('brotli failed: ${said.errors}');
  return said.bytes.length;
}

/// Folds the styles and scripts of each page below [root], which is served at
/// `/apps/<name>/`, into its HTML, so that the first answer draws it. Gives
/// the packed size of each page.
///
/// The sandbox goes first, then styles, scripts that block, modules and
/// pictures, as long as the packed page stays within the [budget]: what is
/// left stays a link. The files stay too, for workers and for other pages.
Future<Map<String, int>> foldPages(PythonPath root, String name) async => {
  for (final page in pagesBelow(root))
    page.relativeTo(root)!.text: await _Page(page, root, name).fold(),
};

/// Where [path] leads when all links are followed. What is not there counts
/// as no link, as in Python's `resolve`.
PythonPath resolved(PythonPath path) {
  try {
    return PythonPath(File(path.text).resolveSymbolicLinksSync());
  } on FileSystemException {
    final parent = path.parent;
    if (parent == path) return path;
    final above = resolved(parent);
    return path.name == '..' ? above.parent : above / path.name;
  }
}

class _Page {
  _Page(this._page, this._root, this._name);

  final PythonPath _page;
  final PythonPath _root;
  final String _name;

  /// The folder that the links of the page start from.
  late PythonPath _here = _page.parent;

  Future<int> fold() async {
    var text = needText(_page);
    var size = await packed(text);
    await for (final change in _changes(text)) {
      final next = change(text);
      if (next == text) continue;
      final nextSize = await packed(next);
      if (nextSize <= budget) (text, size) = (next, nextSize);
    }
    writeText(_page, _unblock(text));
    return size;
  }

  /// Each fold on its own, the one that saves the first paint most first.
  Stream<_Change> _changes(String text) async* {
    final base = _base.firstMatch(text);
    if (base != null) _here = _file(base[1]!) ?? _page.parent;
    final scripts = [
      for (final tag in _all(_script, text))
        if (_find(tag) case final path?) (tag, path),
    ];
    final plain = [
      for (final one in scripts)
        if (!_module.hasMatch(one.$1)) one,
    ];
    for (final (tag, path) in plain) {
      if (path.name != shimName) continue;
      final code = _safe(needText(path).replaceAll(_commentLine, ''));
      yield _swap(
        tag,
        '<script>$code//# sourceURL=/apps/$_name/$shimName\n</script>',
      );
    }
    for (final tag in _all(_sheet, text)) {
      if (_find(tag) case final path?) {
        if (await _style(tag, path) case final change?) yield change;
      }
    }
    for (final (tag, path) in plain) {
      final code = needText(path);
      if (path.name == shimName || code.contains('currentScript')) continue;
      final body = '<script>${_safe(code)}</script>';
      yield _late.hasMatch(tag)
          ? (page) => _last(page.replaceFirst(tag, ''), body)
          : _swap(tag, body);
    }
    final modules = [
      for (final one in scripts)
        if (_module.hasMatch(one.$1)) one,
    ];
    final wanted = _all(_script, text).where(_module.hasMatch).length;
    if (modules.isNotEmpty && modules.length == wanted) {
      final code = await _bundle([for (final (_, path) in modules) path]);
      if (code != null) {
        yield (page) => _modules(page, [
          for (final (tag, _) in modules) tag,
        ], '<script type="module">${_safe(code)}</script>');
      }
    }
    for (final tag in _all(_picture, text)) {
      if (_find(tag) case final path?) {
        final data = 'data:image/svg+xml,${_quote(needText(path))}';
        yield _swap(tag, tag.replaceFirstMapped(_link, (_) => ' src="$data"'));
      }
    }
  }

  /// A style sheet as a `<style>`. One that names files next to itself is only
  /// good in a page that sits there too.
  Future<_Change?> _style(String tag, PythonPath path) async {
    var css = needText(path);
    if (!_ownPlace.hasMatch(css)) {
      final small = await _bun(path, 'css');
      if (small != null && small.isNotEmpty) css = small;
    } else if (path.parent != _here) {
      return null;
    }
    css = css.replaceAll('</style', r'<\/style');
    final media = _media.firstMatch(tag)?[0] ?? '';
    return _swap(tag, '<style$media>$css</style>');
  }

  PythonPath? _find(String tag) {
    final link = _link.firstMatch(tag);
    final path = link == null ? null : _file(link[1]!);
    return path != null && isFile(path) ? path : null;
  }

  /// The file of this app behind [link], or null for another place.
  PythonPath? _file(String link) {
    final plain = link.split('?').first.split('#').first;
    final own = '/apps/$_name/';
    final PythonPath path;
    if (plain.startsWith(own)) {
      path = _root / plain.substring(own.length);
    } else if (_elsewhere.matchAsPrefix(plain) != null) {
      return null;
    } else {
      path = _here / plain;
    }
    return resolved(path).relativeTo(resolved(_root)) == null ? null : path;
  }

  /// The modules and their imports as one, or null when one asks for files
  /// next to itself.
  Future<String?> _bundle(List<PythonPath> paths) async {
    final entry = File('${_here.text}/.fold-entry-$pid.js');
    final from = resolved(_here);
    final String? code;
    try {
      entry.writeAsStringSync(
        [
          for (final path in paths)
            'import "./${_between(from, resolved(path))}";\n',
        ].join(),
      );
      code = await _bun(PythonPath(entry.path), 'js');
    } finally {
      if (entry.existsSync()) entry.deleteSync();
    }
    final tied = code != null && code.contains('import.meta');
    return tied && paths.any((path) => path.parent != _here) ? null : code;
  }
}

/// The way from the folder [from] to [to].
String _between(PythonPath from, PythonPath to) {
  final way = StringBuffer();
  var above = from;
  while (to.relativeTo(above) == null) {
    way.write('../');
    above = above.parent;
  }
  return '$way${to.relativeTo(above)!.text}';
}

List<String> _all(RegExp pattern, String text) => [
  for (final match in pattern.allMatches(text)) match[0]!,
];

_Change _swap(String tag, String body) =>
    (page) => page.replaceFirst(tag, body);

/// Puts [body] at the end of the page, where an async or defer script would
/// run.
String _last(String text, String body) {
  final ends = _bodyEnd.allMatches(text);
  final at = ends.isEmpty ? text.length : ends.last.start;
  return text.replaceRange(at, at, body);
}

/// One module in the place of the last one: modules run in order, after the
/// page is read.
String _modules(String page, List<String> tags, String body) {
  var text = page;
  for (final tag in tags.take(tags.length - 1)) {
    text = text.replaceFirst(tag, '');
  }
  return text.replaceFirst(tags.last, body);
}

/// Bun's small form of a script or a style sheet, or null when Bun cannot
/// read it.
Future<String?> _bun(PythonPath path, String kind) =>
    withScratch('site-bun-', (folder) async {
      final out = folder / 'out.$kind';
      final said = await ask('bun', [
        'build', path.text, '--target', 'browser', '--minify', //
        '--outfile', out.text,
      ], folder: path.parent.text);
      if (said.code == 0) return pythonStrip(needText(out));
      final why = tail(pythonStrip(said.errors), 300);
      stdout.writeln('${path.name} is not folded in, bun says: $why');
      return null;
    });

/// Code that cannot end its own `<script>`.
String _safe(String code) =>
    code.replaceAllMapped(_closing, (match) => '<\\${match[1]}');

/// Python's `urllib.parse.quote`, with what a `data:` link may hold as it is.
String _quote(String text) {
  final out = StringBuffer();
  for (final byte in utf8.encode(text)) {
    final char = String.fromCharCode(byte);
    out.write(
      _plainInUrl.hasMatch(char)
          ? char
          : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
    );
  }
  return '$out';
}

/// A linked script no longer holds up the drawing, unless inline code after it
/// may need it.
String _unblock(String text) {
  final codes = _inline.allMatches(text);
  final after = codes.isEmpty ? -1 : codes.last.start;
  return text.replaceAllMapped(_script, (found) {
    final tag = found[0]!;
    final stays =
        _module.hasMatch(tag) ||
        _late.hasMatch(tag) ||
        tag.contains(shimName) ||
        found.start < after;
    return stays ? tag : tag.replaceFirst('<script', '<script defer');
  });
}
