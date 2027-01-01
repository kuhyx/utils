import 'package:music_theory/src/chords.dart';
import 'package:music_theory/src/scales.dart';
import 'package:python_compat/python_compat.dart';

/// Progressions with a name; degrees count from 1.
const Map<String, List<int>> namedProgressions = {
  'pop': [1, 5, 6, 4],
  'jazz': [2, 5, 1],
  'axis': [6, 4, 1, 5],
  'fifties': [1, 6, 4, 5],
  'article': [1, 6, 3, 7],
};

/// A chord of a progression; its degree counts from 1.
typedef ProgressionChord = ({int degree, String numeral, List<int> notes});

/// The degrees of a progression with a name.
List<int> progressionNamed(String name) {
  if (namedProgressions[name.toLowerCase()] case final List<int> degrees) {
    return degrees;
  }
  final names = namedProgressions.keys.map(pythonReprOf).join(', ');
  throw FormatException(
    'unknown progression ${pythonReprOf(name)}; choose one of ($names)',
  );
}

/// The chords of [degrees] in a key.
List<ProgressionChord> chordsFor(
  int root,
  StepPattern pattern,
  List<int> degrees,
) {
  final table = diatonicChords(root, pattern);
  return [
    for (final degree in degrees)
      if (degree < 1 || degree > table.length)
        throw FormatException('degree $degree is outside 1..${table.length}')
      else
        (
          degree: degree,
          numeral: table[degree - 1].numeral,
          notes: table[degree - 1].notes,
        ),
  ];
}

/// The same progression in another key.
List<ProgressionChord> transposeChords(
  List<ProgressionChord> progression,
  int semitones,
) => [
  for (final (:degree, :numeral, :notes) in progression)
    (
      degree: degree,
      numeral: numeral,
      notes: [for (final note in notes) note + semitones],
    ),
];

/// The numerals as text: `I V vi IV`.
String numeralsOf(List<ProgressionChord> progression) =>
    progression.map((chord) => chord.numeral).join(' ');
