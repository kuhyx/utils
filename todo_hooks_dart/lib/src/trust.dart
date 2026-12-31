import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';

final RegExp _space = pythonRegExp(r'\s+');

/// The checks that may run on this machine, by hash.
///
/// A cloud session can write a note, so a check runs only once kuhy let it.
extension type const Trust(PythonPath _file) {
  /// The hash of [check] as the file has it.
  static String hash(String check) =>
      '${sha256.convert(utf8.encode(pythonStrip(check)))}';

  Set<String> _hashes() => {
    for (final line in pythonSplitLines(pythonReadText(_file.text) ?? ''))
      if (pythonStrip(line) case final row
          when row.isNotEmpty && !row.startsWith('#'))
        row.split(_space).first.toLowerCase(),
  };

  /// Whether [check] may run.
  bool allows(String check) => _hashes().contains(hash(check));

  /// Lets [check] run; [label] tells a reader which note it was. False when it
  /// could run already.
  bool add(String check, String label) {
    final digest = hash(check);
    if (_hashes().contains(digest)) return false;
    final file = File(_file.text);
    if (!file.parent.existsSync()) {
      file.parent.parent.createSync(recursive: true);
      file.parent.createSync();
      onlyMine(file.parent.path, folder: true);
    }
    if (!file.existsSync()) {
      file.createSync();
      onlyMine(file.path);
    }
    final old = file.readAsStringSync();
    final gap = old.isEmpty || old.endsWith('\n') ? '' : '\n';
    final note = pythonStrip(label).split(_space).join(' ');
    file.writeAsStringSync('$gap$digest  # $note\n', mode: FileMode.append);
    return true;
  }
}

/// Lets nobody else read [path].
void onlyMine(String path, {bool folder = false}) {
  final done = Process.runSync('chmod', [if (folder) '700' else '600', path]);
  if (done.exitCode != 0) {
    throw FileSystemException('${done.stderr}'.trim(), path);
  }
}
