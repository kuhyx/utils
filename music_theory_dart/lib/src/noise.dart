import 'dart:math';

import 'package:music_theory/src/fourier.dart';
import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/synth.dart';

/// Noise with the same power at every frequency.
Signal white(int frames, Generator random) => random.uniforms(-1, 1, frames);

/// Noise with the same power in every octave: rain, not hiss.
Signal pink(int frames, Generator random) {
  final source = white(frames, random);
  if (frames <= 1) return source;
  final (:real, :imaginary) = spectrumOf(source);
  real[0] = imaginary[0] = 0;
  for (var i = 1; i < real.length; i++) {
    final scale = 1 / sqrt(i);
    real[i] *= scale;
    imaginary[i] *= scale;
  }
  final shaped = signalOf((real: real, imaginary: imaginary), frames);
  final loudest = peakOf(shaped);
  return signalFrom(frames, (i) => shaped[i] / loudest);
}

/// Short bumps from 0 to 1 at random times, [rateHz] in a second.
///
/// Noise times this is a crackle (20 in a second) or gravel (100).
Signal grains(
  int frames,
  double rateHz,
  double grainSeconds,
  Generator random, {
  int sampleRate = musicSampleRate,
}) {
  final gate = Signal(max(frames, 0));
  if (gate.isEmpty || rateHz <= 0) return gate;
  final count = random.poisson(rateHz * frames / sampleRate);
  final width = max((grainSeconds * sampleRate).toInt(), 1);
  final bump = signalFrom(
    width,
    (i) => 0.5 + 0.5 * cos(pi * (2 * i + 1 - width) / (width + 1)),
  );
  for (final start in [for (var i = 0; i < count; i++) random.below(frames)]) {
    for (var i = 0; i < width && start + i < frames; i++) {
      gate[start + i] = max(gate[start + i], bump[i]);
    }
  }
  return gate;
}
