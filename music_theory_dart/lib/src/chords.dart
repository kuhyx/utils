import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/scales.dart';
import 'package:python_compat/python_compat.dart';

/// How far the notes of each quality are from the root.
const Map<String, List<int>> chordQualities = {
  'major': [0, 4, 7],
  'minor': [0, 3, 7],
  'diminished': [0, 3, 6],
  'augmented': [0, 4, 8],
  'major7': [0, 4, 7, 11],
  'minor7': [0, 3, 7, 10],
  'dominant7': [0, 4, 7, 10],
  'half-diminished7': [0, 3, 6, 10],
};

const List<String> _numerals = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII'];

/// Semitones in a tritone.
const int tritone = 6;

const int _triad = 3;

/// A chord on a degree of a scale, counted from 0.
typedef DiatonicChord = ({
  int degree,
  String numeral,
  String quality,
  List<int> notes,
});

/// The notes of a chord on [root].
List<int> chordNotes(int root, String quality) => [
  for (final offset
      in chordQualities[quality] ??
          (throw FormatException(
            'unknown chord quality ${pythonReprOf(quality)}',
          )))
    root + offset,
];

/// The quality that has these [notes], or null.
String? qualityOf(List<int> notes) {
  if (notes.isEmpty) return null;
  final shape = [for (final note in notes) note - notes.first].join(' ');
  for (final MapEntry(:key, :value) in chordQualities.entries) {
    if (value.join(' ') == shape) return key;
  }
  return null;
}

/// Every second note of the scale from [degree] on.
List<int> stackedThirds(
  int root,
  StepPattern pattern,
  int degree, {
  int size = _triad,
}) => [
  for (var i = 0; i < size; i++) pitchAtDegree(root, pattern, degree + 2 * i),
];

/// The Roman numeral of a degree: small for minor, with ° for diminished.
String romanNumeral(int degree, String quality) {
  final numeral = _numerals[degree % _numerals.length];
  return switch (quality) {
    'minor' || 'minor7' => numeral.toLowerCase(),
    'diminished' || 'half-diminished7' => '${numeral.toLowerCase()}°',
    'augmented' => '$numeral+',
    _ => numeral,
  };
}

/// The chord on every degree of the scale.
List<DiatonicChord> diatonicChords(
  int root,
  StepPattern pattern, {
  int size = _triad,
}) => [
  for (var degree = 0; degree < pattern.length; degree++)
    if (stackedThirds(root, pattern, degree, size: size) case final notes)
      if (qualityOf(notes) ?? 'other' case final quality)
        (
          degree: degree,
          numeral: romanNumeral(degree, quality),
          quality: quality,
          notes: notes,
        ),
];

/// The V7 chord of a key.
List<int> dominantSeventh(int root, StepPattern pattern) =>
    chordNotes(pitchAtDegree(root, pattern, 4), 'dominant7');

/// The first two notes that are a tritone apart, or null.
(int, int)? tritonePair(List<int> notes) {
  for (final (i, low) in notes.indexed) {
    for (final high in notes.skip(i + 1)) {
      if ((high - low) % semitonesPerOctave == tritone) return (low, high);
    }
  }
  return null;
}

/// Where each tense note of V7 goes in I: a semitone up or down.
List<(int, int)> resolution(int root, StepPattern pattern) {
  final targets = [
    for (final note in stackedThirds(root, pattern, 0))
      for (final octave in [-semitonesPerOctave, 0, semitonesPerOctave])
        note + octave,
  ];
  return [
    for (final note in dominantSeventh(root, pattern))
      if (targets.where((to) => (to - note).abs() == 1).firstOrNull
          case final int to)
        (note, to),
  ];
}
