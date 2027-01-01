import 'dart:io';

/// Writes [text] to [file] in one step, its folder too: a reader, or a run
/// that is killed, never sees half of it.
void writeWhole(File file, String text) {
  file.parent.createSync(recursive: true);
  File('${file.path}.$pid.tmp')
    ..writeAsStringSync(text, flush: true)
    ..renameSync(file.path);
}
