import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// The steps of a scale in semitones, twelve in all.
typedef StepPattern = List<int>;

/// The scales that have a name of their own.
const Map<String, StepPattern> stepPatterns = {
  'major': [2, 2, 1, 2, 2, 2, 1],
  'minor': [2, 1, 2, 2, 1, 2, 2],
  'harmonic minor': [2, 1, 2, 2, 1, 3, 1],
  'major pentatonic': [2, 2, 3, 2, 3],
  'minor pentatonic': [3, 2, 2, 3, 2],
  'blues': [3, 2, 1, 1, 3, 2],
  'whole tone': [2, 2, 2, 2, 2, 2],
};

/// The modes: the major scale, each started one step later.
const List<String> modeNames = [
  'ionian', 'dorian', 'phrygian', 'lydian', 'mixolydian', 'aeolian', //
  'locrian',
];

/// The rotation of the major scale that is major.
const int majorRotation = 0;

/// The rotation of the major scale that is natural minor.
const int minorRotation = 5;

/// Gives [pattern] back when it is exactly one octave.
StepPattern validatePattern(StepPattern pattern) {
  final sum = pattern.fold(0, (sum, step) => sum + step);
  if (sum != semitonesPerOctave) {
    throw FormatException(
      'step pattern ${tupleOf(pattern)} sums to $sum, not $semitonesPerOctave',
    );
  }
  if (pattern.any((step) => step <= 0)) {
    throw FormatException(
      'step pattern ${tupleOf(pattern)} has a non-positive step',
    );
  }
  return pattern;
}

/// The same pattern, started [count] steps later.
StepPattern rotatePattern(StepPattern pattern, int count) {
  if (pattern.isEmpty) return pattern;
  final shift = count % pattern.length;
  return [...pattern.skip(shift), ...pattern.take(shift)];
}

/// The pattern of a mode.
StepPattern modePattern(String name) {
  final at = modeNames.indexOf(name.toLowerCase());
  if (at >= 0) return rotatePattern(stepPatterns['major']!, at);
  throw FormatException(
    'unknown mode ${pythonReprOf(name)}; choose one of ${tupleOf(modeNames)}',
  );
}

/// The pattern of a scale or a mode.
StepPattern patternNamed(String name) {
  final key = name.toLowerCase();
  if (stepPatterns[key] case final StepPattern pattern) return pattern;
  if (modeNames.contains(key)) return modePattern(key);
  throw FormatException('unknown scale ${pythonReprOf(name)}');
}

/// How far each degree is from the root, without the octave.
List<int> scaleOffsets(StepPattern pattern) {
  validatePattern(pattern);
  final found = [0];
  for (final step in pattern.take(pattern.length - 1)) {
    found.add(found.last + step);
  }
  return found;
}

/// The notes of one octave of the scale, the next root too.
List<int> buildScale(int root, StepPattern pattern) => [
  for (final offset in scaleOffsets(pattern)) root + offset,
  root + semitonesPerOctave,
];

/// The note of [degree], from 0; it goes on in the octaves above and below.
int pitchAtDegree(int root, StepPattern pattern, int degree) {
  final steps = scaleOffsets(pattern);
  final index = degree % steps.length;
  final octave = (degree - index) ~/ steps.length;
  return root + octave * semitonesPerOctave + steps[index];
}

/// Whether a note is in the scale, in any octave.
bool isInScale(int root, StepPattern pattern, int midi) =>
    scaleOffsets(pattern).contains((midi - root) % semitonesPerOctave);
