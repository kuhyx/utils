import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/scan.dart';

const String _siteIcon = '/logo/favicon.svg';
final RegExp _head = pythonRegExp(r'<head(?:\s[^>]*)?>', ignoreCase: true);
final RegExp _icon = pythonRegExp(
  r'''<link\b[^>]*\brel=["']?(?:shortcut )?icon\b''',
  ignoreCase: true,
);

/// Puts the storage sandbox first in the head of every page below [root], and
/// the icon of the site where there is none; gives the number of pages.
int inject(Place place, PythonPath root, String name) {
  File((place.parts / 'sandbox.js').text).copySync((root / shimName).text);
  final shim = '<script src="/apps/$name/$shimName"></script>';
  final pages = pagesBelow(root);
  for (final page in pages) {
    final text = needText(page);
    final head = _head.firstMatch(text);
    if (head == null) {
      throw Refused(
        '${page.relativeTo(root)!.text} has no <head> to put the sandbox in',
      );
    }
    final icon = _icon.hasMatch(text)
        ? ''
        : '<link rel="icon" href="$_siteIcon">';
    writeText(page, text.replaceRange(head.end, head.end, '$shim$icon'));
  }
  return pages.length;
}

/// Copies the build [dist] to `into/<name>`, sandboxed and scanned.
Future<PythonPath> stage(
  Place place,
  PythonPath dist,
  SiteApp app,
  PythonPath into,
) async {
  if (!isFile(dist / 'index.html')) {
    throw Refused('no index.html in ${dist.text}');
  }
  final root = into / app.name;
  await copyTree(dist, root);
  inject(place, root, app.name);
  final hits = scanTree(root, app.allow);
  if (hits.isNotEmpty) {
    final shown = hits.take(shownHits).join('\n  ');
    throw Refused('private strings in the build:\n  $shown');
  }
  return root;
}
