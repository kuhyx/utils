import 'dart:io';

import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/wav.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// The version that a manifest names. Python and Dart make the same bytes, so
/// both have the same one.
const String musicTheoryVersion = '0.1.0';

/// What made one file, so that it can be made again.
typedef Entry = Map<String, Object?>;

/// Writes [signal] to [path] and tells what it was made from.
Entry writeRecorded(
  PythonPath path,
  Signal signal, {
  required Map<String, Object> recipe,
  required int sampleRate,
}) => {
  'sha256': writeWav(path.text, signal, sampleRate: sampleRate),
  'file': path.name,
  'recipe': recipe,
  'music_theory_version': musicTheoryVersion,
  'sample_rate': sampleRate,
  'frames': signal.length,
  'seconds': secondsOfSignal(signal, sampleRate: sampleRate),
};

/// The entries of a manifest by file name; no file has none.
Map<String, Object?> readManifest(PythonPath path) {
  if (!FileSystemEntity.isFileSync(path.text)) return {};
  return switch (pythonJsonDecode(textOf(path))) {
    final Map<String, Object?> entries => entries,
    _ => throw FormatException('$path does not hold a manifest object'),
  };
}

/// Writes the entries, sorted by file name.
void writeManifest(PythonPath path, Map<String, Object?> entries) {
  Directory(path.parent.text).createSync(recursive: true);
  File(path.text).writeAsStringSync(
    '${pythonJsonEncode(entries, indent: 2, sortKeys: true)}\n',
  );
}
