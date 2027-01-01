import 'dart:math';

/// A ratio of two small whole numbers.
typedef JustRatio = ({int up, int down});

/// The pure intervals, as the harmonics of a tone give them.
const Map<String, JustRatio> justRatios = {
  'unison': (up: 1, down: 1),
  'octave': (up: 2, down: 1),
  'perfect fifth': (up: 3, down: 2),
  'perfect fourth': (up: 4, down: 3),
  'major third': (up: 5, down: 4),
  'minor third': (up: 6, down: 5),
  'major sixth': (up: 5, down: 3),
  'minor second': (up: 16, down: 15),
};

/// Half of the octave; no ratio of whole numbers gives it.
const double tritoneRatio = sqrt2;

/// A fifth this close to 3/2 is good enough; twelve is the first number of
/// steps that has one.
const double acceptableFifthError = 0.002;

/// So many pure fifths come back to almost the same note.
const int fifthsInCycle = 12;

/// The octaves that they pass.
const int octavesInCycle = 7;

const double _pureFifth = 1.5;

/// How close an octave in equal steps comes to a pure fifth.
typedef DivisionScore = ({int divisions, int step, double ratio, double error});

/// The first [count] harmonics of a tone.
List<double> harmonicSeries(double fundamental, int count) => [
  for (var n = 1; n <= count; n++) fundamental * n,
];

/// Cycles of the lower note until the wave of both repeats.
int repeatCycles(JustRatio ratio) => ratio.down;

/// What twelve pure fifths are off seven octaves, about 1.0136.
double pythagoreanComma() =>
    pow(_pureFifth, fifthsInCycle) / pow(2.0, octavesInCycle);

/// The ratio after [count] pure fifths, back in one octave.
double stackFifths(int count) {
  var ratio = pow(_pureFifth, count).toDouble();
  while (ratio >= 2) {
    ratio /= 2;
  }
  return ratio;
}

/// The step of an equal division that is closest to a pure fifth.
DivisionScore fifthError(int divisions) {
  if (divisions <= 0) {
    throw FormatException('divisions must be positive, got $divisions');
  }
  // Never half way: the logarithm has no end.
  final step = (divisions * (log(_pureFifth) / ln2)).round();
  final ratio = pow(2.0, step / divisions).toDouble();
  return (
    divisions: divisions,
    step: step,
    ratio: ratio,
    error: (ratio / _pureFifth - 1).abs(),
  );
}

/// Every division up to [most], the best fifth first.
List<DivisionScore> bestDivisions(int most) =>
    [for (var n = 1; n <= most; n++) fifthError(n)]..sort((a, b) {
      final order = a.error.compareTo(b.error);
      return order != 0 ? order : a.divisions.compareTo(b.divisions);
    });

/// The smallest division with a fifth within [tolerance], or null.
int? firstAcceptableDivision(
  int most, {
  double tolerance = acceptableFifthError,
}) {
  for (var n = 1; n <= most; n++) {
    if (fifthError(n).error <= tolerance) return n;
  }
  return null;
}

/// How often in a second two close tones beat.
double beatFrequency(double one, double other) => (one - other).abs();
