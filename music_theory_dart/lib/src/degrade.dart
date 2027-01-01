import 'dart:math';

import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/recipe.dart';
import 'package:music_theory/src/synth.dart';

/// From here on the piece changes to a darker mode.
const double _modeThreshold = 0.5;
const double _tempoDrop = 0.35;
const double _mostRests = 0.5;
const double _mostCents = 30;
const double _brightCutoff = 9000;
const double _darkCutoff = 700;
const double _cleanBits = 16;
const double _crushedBits = 8;
const double _mostNoise = 0.02;

/// The darker neighbour of each bright mode.
const Map<String, String> darkerModes = {
  'major': 'minor',
  'ionian': 'aeolian',
  'lydian': 'dorian',
  'mixolydian': 'aeolian',
  'dorian': 'phrygian',
  'major pentatonic': 'minor pentatonic',
  'minor': 'harmonic minor',
  'aeolian': 'harmonic minor',
};

double _clamped(double amount) => amount.clamp(0, 1);

/// The darker neighbour of [mode]; one that has none stays.
String darkerMode(String mode) => darkerModes[mode.toLowerCase()] ?? mode;

/// The recipe that is played: slower and darker, by its own amount.
Recipe degradedRecipe(Recipe recipe) {
  final amount = _clamped(recipe.degrade);
  return recipe.copyWith(
    mode: amount >= _modeThreshold ? darkerMode(recipe.mode) : recipe.mode,
    tempo: recipe.tempo * (1 - _tempoDrop * amount),
    degrade: amount,
  );
}

/// How likely a note of the melody is missing.
double restProbability(double amount) => _mostRests * _clamped(amount);

/// How far a note is out of tune; a clean one takes no number of [random].
double detuneCents(double amount, Generator random) => amount <= 0
    ? 0
    : random.uniform(-_mostCents, _mostCents) * _clamped(amount);

/// numpy's `round`: a half goes to the even neighbour.
double _rounded(double value) {
  final near = value.roundToDouble();
  final isHalf = (value - value.truncateToDouble()).abs() == 0.5;
  return isHalf ? 2 * (value / 2).roundToDouble() : near;
}

/// The signal with only 2^[bits] steps of loudness from 0 to 1.
Signal bitcrush(Signal signal, double bits) {
  final levels = pow(2.0, bits).toDouble();
  return signalFrom(
    signal.length,
    (i) => _rounded(signal[i] * levels) / levels,
  );
}

/// The sound of a worn tape: fewer steps, noise and no high tones.
Signal wornSignal(Signal signal, double by, int sampleRate, int seed) {
  final amount = _clamped(by);
  if (amount == 0) return Signal.fromList(signal);
  final cutoff = _brightCutoff + (_darkCutoff - _brightCutoff) * amount;
  final bits = _cleanBits + (_crushedBits - _cleanBits) * amount;
  final random = Generator([seed]);
  final crushed = bitcrush(signal, bits);
  final noisy = signalFrom(
    crushed.length,
    (i) => crushed[i] + random.standardNormal() * _mostNoise * amount,
  );
  final once = lowpass(noisy, cutoff, sampleRate: sampleRate);
  return lowpass(once, cutoff, sampleRate: sampleRate);
}
