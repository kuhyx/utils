import 'package:music_theory/src/manifest.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sfx_presets.dart';
import 'package:python_compat/python_compat.dart';

/// The file beside the sounds that says how each was made.
const String manifestName = 'MANIFEST.json';

/// Renders the sound effects called [names], or all of them, to [folder], and
/// adds them to its manifest. Returns all entries of the manifest.
Map<String, Object?> renderSounds(
  PythonPath folder, {
  int sampleRate = sfxSampleRate,
  List<String>? names,
}) {
  final manifest = folder / manifestName;
  final entries = readManifest(manifest);
  for (final name in names ?? sfxPresets.keys) {
    final sound = sfxPreset(name).atRate(sampleRate);
    entries['$name.wav'] = writeRecorded(
      folder / '$name.wav',
      renderSfx(sound),
      recipe: sound.toJson(),
      sampleRate: sampleRate,
    );
  }
  writeManifest(manifest, entries);
  return entries;
}
