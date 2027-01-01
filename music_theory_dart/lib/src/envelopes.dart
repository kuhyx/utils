import 'dart:math';

import 'package:music_theory/src/synth.dart';
import 'package:python_compat/python_compat.dart';

/// The volume of a hit: attack, hold and decay in seconds.
///
/// [punch] makes the start of the hold louder. [curve] is how fast the decay
/// falls: 5 ends 43 dB down, 10 sounds cut off.
class Shape {
  /// Creates the shape.
  const Shape({
    this.attack = 0.005,
    this.hold = 0.05,
    this.punch = 0,
    this.decay = 0.2,
    this.curve = 5,
  });

  /// Seconds until it is at full volume.
  final double attack;

  /// Seconds at full volume.
  final double hold;

  /// How much louder the hold starts.
  final double punch;

  /// Seconds until it is silent again.
  final double decay;

  /// How fast the decay falls.
  final double curve;

  /// The whole length.
  double get seconds => attack + hold + decay;

  /// The volume at each sample.
  Signal gain({int sampleRate = musicSampleRate}) {
    final head = adsr(
      (attack: attack, decay: 0, sustain: 1, release: 0),
      attack + hold,
      sampleRate: sampleRate,
    );
    final start = min((attack * sampleRate).toInt(), head.length);
    final held = head.length - start;
    for (var i = 0; i < held; i++) {
      head[start + i] *= 1 + punch * (1 - i / held);
    }
    final frames = (decay * sampleRate).toInt();
    // It also goes down in a straight line, so the last sample is silent.
    final tail = signalFrom(
      frames,
      (i) => exp(-curve * (i / frames)) * (1 - i / frames),
    );
    return joined([head, tail]);
  }
}

/// A fall by the same ratio in every [timeConstant] seconds.
Signal exponential(
  int frames,
  double timeConstant, {
  int sampleRate = musicSampleRate,
}) {
  if (timeConstant <= 0) {
    throw FormatException(
      'time constant must be positive, got ${pythonFloat(timeConstant)}',
    );
  }
  return signalFrom(frames, (i) => exp(-(i / sampleRate) / timeConstant));
}
