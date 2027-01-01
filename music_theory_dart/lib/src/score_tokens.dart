import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/sequencer.dart';
import 'package:python_compat/python_compat.dart';

/// How long each letter of a drum part lasts.
const double drumStepBeats = 0.5;

const String _rest = '-';

const Map<String, DrumKind?> _drums = {
  'k': DrumKind.kick,
  's': DrumKind.snare,
  'h': DrumKind.hat,
  '.': null,
};

/// One thing in a bar: a note, a drum, or a rest when it is neither.
typedef Step = ({int? midi, DrumKind? drum, double beats});

/// The steps of one bar.
typedef Bar = List<Step>;

/// [text] split at its spaces, as Python's `split()` does.
List<String> wordsOf(String text) => [
  for (final word in text.split(RegExp('[$pythonSpaceClass]+')))
    if (word.isNotEmpty) word,
];

/// Reads a number above 0.
double positiveOf(String text, String what) {
  final value = pythonFloatOf(text) ?? 0;
  if (value > 0 && value.isFinite) return value;
  throw FormatException(
    '$what must be a positive number, got ${pythonReprOf(text)}',
  );
}

/// Reads a whole number, [least] or more.
int countOf(String text, String what, int least) {
  final value = RegExp(r'^[0-9]+$').hasMatch(text) ? int.tryParse(text) : null;
  if (value != null && value >= least) return value;
  throw FormatException(
    '$what must be an integer >= $least, got ${pythonReprOf(text)}',
  );
}

/// Reads `C#4/2`: a note of two beats; `-` is a rest, and one beat is the
/// default.
Step noteStep(String token) {
  final cut = token.indexOf('/');
  final name = cut < 0 ? token : token.substring(0, cut);
  final length = cut < 0 ? '' : token.substring(cut + 1);
  final beats = positiveOf(length.isEmpty ? '1' : length, 'note length');
  return (
    midi: name == _rest ? null : parseNote(name),
    drum: null,
    beats: beats,
  );
}

/// Reads one letter of a drum part.
Step drumStep(String token) {
  if (!_drums.containsKey(token)) {
    throw FormatException(
      'unknown drum step ${pythonReprOf(token)}; use k, s, h or .',
    );
  }
  return (midi: null, drum: _drums[token], beats: drumStepBeats);
}
