import 'dart:math';

import 'package:music_theory/src/fourier.dart';
import 'package:music_theory/src/synth.dart';
import 'package:python_compat/python_compat.dart';

/// With fewer bands there is no line to fit.
const int _leastBands = 2;

/// How many Hz lie between two parts of the spectrum of [frames] samples.
double _binWidth(int frames, int sampleRate) => 1 / (frames * (1 / sampleRate));

/// The frequency of the strongest part of [signal]; 0 for silence.
double dominantFrequency(Signal signal, {int sampleRate = musicSampleRate}) {
  if (signal.isEmpty) return 0;
  final spectrum = strengths(signal);
  var best = 0;
  for (var i = 1; i < spectrum.length; i++) {
    if (spectrum[i] > spectrum[best]) best = i;
  }
  return best * _binWidth(signal.length, sampleRate);
}

/// The mean frequency, by strength: the lower, the darker.
double spectralCentroid(Signal signal, {int sampleRate = musicSampleRate}) {
  if (signal.isEmpty) return 0;
  final width = _binWidth(signal.length, sampleRate);
  var (total, weighted) = (0.0, 0.0);
  for (final (i, strength) in strengths(signal).indexed) {
    total += strength;
    weighted += i * width * strength;
  }
  return total == 0 ? 0 : weighted / total;
}

/// The power in each part of the spectrum from [low] Hz up to, not with,
/// [high].
List<double> _powers(Signal spectrum, double width, double low, double high) =>
    [
      for (final (i, strength) in spectrum.indexed)
        if (i * width >= low && i * width < high) strength * strength,
    ];

double _sum(List<double> values) => values.fold(0, (sum, one) => sum + one);

/// The power of [signal] from [low] Hz up to, not with, [high].
double bandEnergy(
  Signal signal,
  double low,
  double high, {
  int sampleRate = musicSampleRate,
}) {
  if (signal.isEmpty) return 0;
  final width = _binWidth(signal.length, sampleRate);
  return _sum(_powers(strengths(signal), width, low, high));
}

/// How much the power grows with each octave, as a power of two: 0 is white
/// noise, -1 is pink.
double spectralSlope(
  Signal signal, {
  int sampleRate = musicSampleRate,
  double low = 100,
  double high = 8000,
}) {
  final edges = [low];
  while (edges.last > 0 && edges.last * 2 <= high) {
    edges.add(edges.last * 2);
  }
  if (edges.length <= _leastBands) {
    throw FormatException(
      '${pythonFloat(low)}..${pythonFloat(high)} Hz spans fewer than '
      '$_leastBands octave bands',
    );
  }
  final spectrum = strengths(signal);
  final width = _binWidth(signal.length, sampleRate);
  final densities = [
    for (final edge in edges.take(edges.length - 1))
      _powers(spectrum, width, edge, edge * 2),
  ].map((powers) => log(_sum(powers) / powers.length) / ln2).toList();
  // The bands are one octave apart, so the line is fitted to 0, 1, 2...
  final middle = (densities.length - 1) / 2;
  final mean = _sum(densities) / densities.length;
  var (up, across) = (0.0, 0.0);
  for (final (i, density) in densities.indexed) {
    up += (i - middle) * (density - mean);
    across += (i - middle) * (i - middle);
  }
  return up / across;
}
