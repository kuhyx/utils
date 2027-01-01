import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';

const String _source = 'https://fonts.gstatic.com/s/';
const List<String> _bundles = ['main.dart.js', 'main.dart.wasm'];
const int _atOnce = 16;
final RegExp _version = RegExp('/v[0-9]+(?=/)');
final RegExp _family = RegExp('[a-z0-9]');
final RegExp _file = RegExp(r'[A-Za-z0-9_.-]+\.(?:woff2|ttf|otf)');

/// The font paths that the Flutter bundles below [root] can ask for.
///
/// A Flutter web build names Roboto and some 700 Noto pieces by path and loads
/// one when a letter needs it.
Set<String> namedFonts(PythonPath root) => {
  for (final path in below(root))
    if (_bundles.contains(path.name) && isFile(path))
      ...fontsIn(String.fromCharCodes(File(path.text).readAsBytesSync())),
};

/// The font paths in [text]. It looks for `/v<number>/` first: a pattern that
/// starts with the family name would start at every letter of some megabytes.
Set<String> fontsIn(String text) {
  final found = <String>{};
  var end = 0;
  for (final version in _version.allMatches(text)) {
    var start = version.start;
    while (start > end && _family.hasMatch(text[start - 1])) {
      start--;
    }
    if (start == version.start) continue;
    final file = _file.matchAsPrefix(text, version.end + 1);
    if (file == null) continue;
    end = file.end;
    found.add(text.substring(start, end));
  }
  return found;
}

/// One font of Google's static host.
Future<List<int>> fetchFont(String path) => download('$_source$path');

/// Copies each font that [root] names and [into] lacks there; returns how many
/// were new.
///
/// The policy blocks Google's host, so all apps share one copy, and
/// `sandbox.js` sends the requests of the engine there.
Future<int> mirrorFonts(
  PythonPath root,
  PythonPath into, {
  Future<List<int>> Function(String path) get = fetchFont,
}) async {
  final missing = [
    for (final path in namedFonts(root))
      if (!isFile(into / path)) path,
  ]..sort(compareByCodePoint);
  var next = 0;
  Future<void> work() async {
    while (next < missing.length) {
      final path = missing[next++];
      final target = into / path;
      Directory(target.parent.text).createSync(recursive: true);
      replaceFile(target, await get(path));
    }
  }

  await Future.wait([
    for (var n = min(_atOnce, missing.length); n > 0; n--) work(),
  ]);
  return missing.length;
}
