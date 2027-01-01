import 'dart:math';

import 'package:music_theory/src/synth.dart';
import 'package:python_compat/python_compat.dart';

/// What a filter lets through.
enum FilterKind {
  /// What is below the cutoff.
  lowpass,

  /// What is above it.
  highpass,

  /// What is around it.
  bandpass,
}

/// The resonance without a peak at the cutoff.
const double flatQ = 1 / sqrt2;

/// So many samples share one cutoff: a sweep is far slower.
const int filterBlock = 64;

/// The five numbers of a filter with two poles, from the "Audio EQ Cookbook"
/// of Robert Bristow-Johnson.
typedef Coefficients = ({
  double b0,
  double b1,
  double b2,
  double a1,
  double a2,
});

/// The numbers for one cutoff.
Coefficients coefficients(
  FilterKind kind,
  double cutoff,
  double q, {
  int sampleRate = musicSampleRate,
}) {
  final hz = min(max(cutoff, 10), 0.49 * sampleRate);
  final angle = 2 * pi * hz / sampleRate;
  final cosine = cos(angle);
  final alpha = sin(angle) / (2 * q);
  final a0 = 1 + alpha;
  final (b0, b1, b2) = switch (kind) {
    FilterKind.lowpass => ((1 - cosine) / 2, 1 - cosine, (1 - cosine) / 2),
    FilterKind.highpass => ((1 + cosine) / 2, -(1 + cosine), (1 + cosine) / 2),
    FilterKind.bandpass => (alpha, 0.0, -alpha),
  };
  return (
    b0: b0 / a0,
    b1: b1 / a0,
    b2: b2 / a0,
    a1: -2 * cosine / a0,
    a2: (1 - alpha) / a0,
  );
}

/// Filters [signal]; [cutoff] has one value for all or one for each sample.
Signal biquad(
  Signal signal,
  FilterKind kind,
  List<double> cutoff, {
  double q = flatQ,
  int sampleRate = musicSampleRate,
}) {
  if (q <= 0) {
    throw FormatException('q must be positive, got ${pythonFloat(q)}');
  }
  if (cutoff.length != 1 && cutoff.length != signal.length) {
    throw FormatException(
      'need one cutoff per sample: ${cutoff.length} for ${signal.length}',
    );
  }
  final out = Signal(signal.length);
  var (one, two) = (0.0, 0.0);
  for (var start = 0; start < signal.length; start += filterBlock) {
    final (:b0, :b1, :b2, :a1, :a2) = coefficients(
      kind,
      cutoff[cutoff.length == 1 ? 0 : start],
      q,
      sampleRate: sampleRate,
    );
    final end = min(start + filterBlock, signal.length);
    for (var i = start; i < end; i++) {
      final x = signal[i];
      final y = b0 * x + one;
      one = b1 * x - a1 * y + two;
      two = b2 * x - a2 * y;
      out[i] = y;
    }
  }
  return out;
}
