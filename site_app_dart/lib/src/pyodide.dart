import 'dart:io';

import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/squeeze.dart';
import 'package:site_app/src/tools.dart';

/// The release of Pyodide that the apps use.
const String pyodideVersion = '314.0.8';
const String _stamp = 'VERSION';

/// The address of the full release [version], so that `loadPackage` finds
/// numpy, pillow and the rest on this site.
String pyodideUrl(String version) =>
    'https://github.com/pyodide/pyodide/releases/download/$version/'
    'pyodide-$version.tar.bz2';

/// Puts Pyodide (Python in the browser) at `/apps/shared/pyodide/`, once for
/// every app; false when [version] was there already.
Future<bool> installPyodide(
  Place place,
  String version, {
  String Function(String version) url = pyodideUrl,
}) async {
  final target = place.shared / 'pyodide';
  final there = pythonReadText((target / _stamp).text);
  if (there != null && pythonStrip(there) == version) return false;
  Directory(place.shared.text).createSync(recursive: true);
  await withLock(
    place.lock('shared'),
    () => withScratch('.pyodide-', (folder) async {
      final packed = folder / 'release.tar.bz2';
      await downloadTo(url(version), packed);
      final said = await ask('tar', [
        '-xjf', packed.text, '-C', folder.text, //
      ]);
      if (said.code != 0) throw Refused('tar failed: ${said.errors}');
      final fresh = folder / 'pyodide';
      await squeeze(fresh);
      writeText(fresh / _stamp, '$version\n');
      dropTree(target);
      Directory(fresh.text).renameSync(target.text);
    }, within: place.shared),
  );
  return true;
}
