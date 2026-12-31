import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// `path.is_file()`: links are followed.
bool isFile(PythonPath path) => FileSystemEntity.isFileSync(path.text);

/// `path.is_dir()`: links are followed.
bool isFolder(PythonPath path) => FileSystemEntity.isDirectorySync(path.text);

/// `path.exists()`: links are followed.
bool pathExists(PythonPath path) =>
    FileSystemEntity.typeSync(path.text) != FileSystemEntityType.notFound;

/// The text of a file; empty when it is absent or not UTF-8.
String readText(PythonPath path) => pythonReadText(path.text) ?? '';

/// A file that the contract needs is there but cannot be read.
class Unreadable implements Exception {
  /// Says which one.
  const Unreadable(this.path);

  /// The file.
  final PythonPath path;

  @override
  String toString() => '$path: not a readable UTF-8 file';
}

/// The text of a file that must be there. Throws [Unreadable].
String needText(PythonPath path) =>
    pythonReadText(path.text) ?? (throw Unreadable(path));

/// Writes [text] to [path], with its folders; [runs] makes it a program.
void writeText(PythonPath path, String text, {bool runs = false}) {
  File(path.text)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  if (runs) Process.runSync('chmod', ['755', path.text]);
}

/// One folder of [osWalk]. Names taken out of [dirs] are not entered.
class WalkStep {
  /// A folder with the names in it.
  WalkStep(this.root, this.dirs, this.files);

  /// The folder.
  final PythonPath root;

  /// Names of the folders in it, links to folders included.
  final List<String> dirs;

  /// Names of everything else in it.
  final List<String> files;
}

/// `os.walk(top)`: from the top down; links to folders are not entered.
Iterable<WalkStep> osWalk(PythonPath top) sync* {
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(top.text).listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  final step = WalkStep(top, [], []);
  final links = <String>{};
  for (final entry in entries) {
    final name = entry.path.substring(entry.path.lastIndexOf('/') + 1);
    if (entry is Link) links.add(name);
    final folder =
        entry is Directory || (entry is Link && isFolder(top / name));
    (folder ? step.dirs : step.files).add(name);
  }
  yield step;
  for (final name in step.dirs) {
    if (!links.contains(name)) yield* osWalk(top / name);
  }
}

/// `sorted(folder.glob(...))` for a pattern without `/`: what is in [folder]
/// with a name that [name] matches.
List<PythonPath> globSorted(PythonPath folder, RegExp name) {
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(folder.text).listSync(followLinks: false);
  } on FileSystemException {
    return [];
  }
  return [
    for (final entry in entries)
      if (entry.path.substring(entry.path.lastIndexOf('/') + 1) case final own
          when name.hasMatch(own))
        folder / own,
  ]..sort((a, b) => a.compareTo(b));
}

/// The workflow files of a repo, sorted.
List<PythonPath> workflowFiles(PythonPath repo) => globSorted(
  repo / '.github/workflows',
  RegExp(r'^.*\.y.*ml$', dotAll: true),
);
