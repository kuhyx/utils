import 'dart:convert';
import 'dart:io';

import 'package:app_errors/src/signature.dart';
import 'package:app_errors/src/store.dart';
import 'package:python_compat/python_compat.dart';

const String _suffix = '.jsonl';
const String _claimed = '.jsonl.ingesting';

/// One report of the spool.
typedef SpoolLine = ({String app, String id, Object? entry});

/// How the apps of this PC report: one JSON line each in `<folder>/<app>.jsonl`.
///
/// [claim] renames a file before it is read, so a line that an app writes
/// meanwhile goes to a new file and is not lost.
class Spool {
  /// The spool in [folder].
  Spool(this.folder);

  /// Where the files are.
  final Directory folder;
  final List<File> _taken = [];

  /// Every line of the spool; [clear] then deletes the files.
  ///
  /// A file that an earlier run took and did not finish comes first: the new
  /// one of that app waits for the next run.
  List<SpoolLine> claim() {
    if (!folder.existsSync()) return const [];
    for (final file in folder.listSync().whereType<File>()) {
      if (!file.path.endsWith(_suffix)) continue;
      final claimed = '${_cut(file.path, _suffix)}$_claimed';
      if (!File(claimed).existsSync()) file.renameSync(claimed);
    }
    _taken
      ..clear()
      ..addAll(
        folder.listSync().whereType<File>().where(
          (file) => file.path.endsWith(_claimed),
        ),
      )
      ..sort((a, b) => compareByCodePoint(a.path, b.path));
    return [for (final file in _taken) ..._linesOf(file)];
  }

  /// Deletes the files that [claim] read.
  void clear() {
    for (final file in _taken) {
      file.deleteSync();
    }
    _taken.clear();
  }

  static String _cut(String text, String end) =>
      text.substring(0, text.length - end.length);

  static Iterable<SpoolLine> _linesOf(File file) sync* {
    final app = _cut(file.uri.pathSegments.last, _claimed);
    if (!appName.hasMatch(app)) return;
    // One broken byte must not hold up the reports of all apps.
    final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    for (final line in pythonSplitLines(text)) {
      final Object? entry;
      try {
        entry = pythonJsonDecode(line);
      } on FormatException {
        continue;
      }
      yield (app: app, id: 'spool/${hexDigest(line, 20)}', entry: entry);
    }
  }
}
