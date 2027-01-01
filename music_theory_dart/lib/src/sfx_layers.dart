import 'dart:convert';

import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/envelopes.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sweep.dart';
import 'package:music_theory/src/synth.dart';

/// The checksum of a zip file.
int crc32(List<int> bytes) {
  var sum = 0xffffffff;
  for (final byte in bytes) {
    sum ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      sum = (sum & 1) * 0xedb88320 ^ (sum >>> 1);
    }
  }
  return sum ^ 0xffffffff;
}

/// A sound effect whose seed comes from its name.
Sfx makeSfx(String name, List<Layer> layers, {double peak = defaultPeak}) =>
    Sfx(name, layers, seed: crc32(utf8.encode(name)), peak: peak);

/// A click of high noise: the moment of contact.
Layer transient({
  double seconds = 0.01,
  double highHz = 2500,
  double gain = 0.8,
}) => Layer(
  const Tone(Wave.noise),
  Shape(attack: 0, hold: 0.002, decay: seconds, curve: 6),
  filter: Filter(FilterKind.highpass, hz: [highHz]),
  gain: gain,
);

/// A falling sine: weight that is felt more than heard.
Layer sub(double from, double to, double seconds, {double gain = 0.9}) => Layer(
  Tone(Wave.sine, pitch: Pitch(hz: [from, to])),
  Shape(attack: 0.003, hold: 0, decay: seconds, curve: 3),
  gain: gain,
);

/// Noise around a frequency that glides through [hz]: air.
Layer whoosh(
  List<double> hz,
  Shape shape, {
  double q = 2,
  double gain = 1,
  Wave wave = Wave.noise,
}) => Layer(
  Tone(wave),
  shape,
  filter: Filter(FilterKind.bandpass, hz: hz, resonance: q),
  gain: gain,
);

/// Low noise: a tail, thunder, the thud under a hit.
Layer rumble(double cutoff, Shape shape, {double gain = 0.7}) => Layer(
  const Tone(Wave.noise),
  shape,
  filter: Filter(FilterKind.lowpass, hz: [cutoff]),
  gain: gain,
);

/// Single grains of noise, [rate] in a second: fire or gravel.
Layer crackle(double rate, Shape shape, Filter filter, {double gain = 0.6}) =>
    Layer(
      const Tone(Wave.noise),
      shape,
      filter: filter,
      grit: Grit(grainRate: rate),
      gain: gain,
    );

/// A struck sine that rings out.
Layer chime(double hz, double seconds, {double gain = 0.6, double delay = 0}) =>
    Layer(
      Tone(Wave.sine, pitch: Pitch(hz: [hz])),
      Shape(attack: 0.002, hold: 0, decay: seconds, curve: 4),
      gain: gain,
      delay: delay,
    );
