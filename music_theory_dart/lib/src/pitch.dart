import 'dart:math';

import 'package:python_compat/python_compat.dart';

/// The pitch that all others come from, in hertz.
const double a4Hz = 440;

/// Its MIDI number.
const int a4Midi = 69;

/// Equal steps in an octave.
const int semitonesPerOctave = 12;

/// A semitone has 100 cents.
const double centsPerOctave = 1200;

/// The notes of an octave, with sharps.
const List<String> noteNames = [
  'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B', //
];

const Map<String, String> _flatToSharp = {
  'Db': 'C#', 'Eb': 'D#', 'Gb': 'F#', 'Ab': 'G#', 'Bb': 'A#', //
};

/// Middle C, 60, is C4: octave 0 starts at 12.
const int _octaveOffset = 1;

final RegExp _note = RegExp(r'^(.*?)([-0-9]*)$', dotAll: true);

double _log2(double value) => log(value) / ln2;

/// What a distance in semitones multiplies a frequency by.
double semitoneRatio(num semitones) =>
    pow(2.0, semitones / semitonesPerOctave).toDouble();

/// The frequency of a MIDI note.
double midiToHz(num midi) => a4Hz * semitoneRatio(midi - a4Midi);

/// The MIDI number of a frequency, with a fraction.
double hzToMidi(double hz) {
  if (hz <= 0) {
    throw FormatException('frequency must be positive, got ${pythonFloat(hz)}');
  }
  return a4Midi + semitonesPerOctave * _log2(hz / a4Hz);
}

/// The size of a frequency ratio in cents.
double cents(double ratio) {
  if (ratio <= 0) {
    throw FormatException('ratio must be positive, got ${pythonFloat(ratio)}');
  }
  return centsPerOctave * _log2(ratio);
}

/// The name of a MIDI note: 69 is `A4`.
String noteName(int midi) {
  final index = midi % semitonesPerOctave;
  final octave = (midi - index) ~/ semitonesPerOctave;
  return '${noteNames[index]}${octave - _octaveOffset}';
}

/// The MIDI number of a name such as `A4`, `C#3` or `Bb2`.
int parseNote(String name) {
  final found = _note.firstMatch(name)!;
  final (letters, digits) = (found[1]!, found[2]!);
  if (letters.isEmpty || digits.isEmpty) {
    throw FormatException('not a note name: ${pythonReprOf(name)}');
  }
  final index = noteNames.indexOf(_flatToSharp[letters] ?? letters);
  if (index < 0) {
    throw FormatException('unknown pitch class in ${pythonReprOf(name)}');
  }
  final octave = int.tryParse(digits);
  if (octave == null) {
    throw FormatException(
      'invalid literal for int() with base 10: ${pythonReprOf(digits)}',
    );
  }
  return (octave + _octaveOffset) * semitonesPerOctave + index;
}

/// Every note moved by the same distance.
List<int> transpose(List<int> midis, int semitones) => [
  for (final midi in midis) midi + semitones,
];

/// The note within its octave, 0 (C) to 11 (B).
int pitchClass(int midi) => midi % semitonesPerOctave;
