import 'dart:math';

import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/words.dart';

/// How the frequency of a sound moves while it lasts.
class Pitch {
  /// Creates the movement.
  const Pitch({
    this.hz = const [a4Hz],
    this.glide = 0,
    this.vibratoSemitones = 0,
    this.vibratoHz = 6,
    this.arpRatio = 1,
    this.arpAt = 0,
    this.jumpSemitones = 0,
    this.jumpEvery = 0.015,
    this.repeat = 0,
  });

  /// The frequencies it glides through.
  final List<double> hz;

  /// Seconds of the glide; 0 is the whole sound.
  final double glide;

  /// How far the vibrato goes to each side.
  final double vibratoSemitones;

  /// How fast the vibrato is.
  final double vibratoHz;

  /// The jump of the frequency at [arpAt].
  final double arpRatio;

  /// When the frequency jumps, in seconds; 0 is never.
  final double arpAt;

  /// How far the random jumps go to each side.
  final double jumpSemitones;

  /// Seconds between two random jumps.
  final double jumpEvery;

  /// Seconds after which the glide starts again; 0 is never.
  final double repeat;

  /// Every field as plain data, for the manifest.
  Map<String, Object> toJson() => {
    'hz': hz,
    'glide': glide,
    'vibrato_semitones': vibratoSemitones,
    'vibrato_hz': vibratoHz,
    'arp_ratio': arpRatio,
    'arp_at': arpAt,
    'jump_semitones': jumpSemitones,
    'jump_every': jumpEvery,
    'repeat': repeat,
  };
}

/// The frequency at each of [moments] of a glide through [points] in [span]
/// seconds. It is even to the ear: the same ratio in the same time.
Signal glide(List<double> points, Signal moments, double span) {
  if (points.isEmpty || points.reduce(min) <= 0) {
    throw FormatException(
      'glide needs positive frequencies, got ${tupleOf(points)}',
    );
  }
  final parts = points.length - 1;
  if (parts == 0 || span <= 0) {
    return Signal(moments.length)..fillRange(0, moments.length, points.last);
  }
  final logs = [for (final point in points) log(point)];
  final width = span / parts;
  final anchors = [for (var i = 0; i < parts; i++) i * width, span];
  return signalFrom(moments.length, (i) {
    final moment = moments[i];
    if (moment >= span) return exp(logs.last);
    var at = min(moment ~/ width, parts - 1);
    while (anchors[at] > moment) {
      at--;
    }
    while (anchors[at + 1] <= moment) {
      at++;
    }
    final slope = (logs[at + 1] - logs[at]) / (anchors[at + 1] - anchors[at]);
    return exp(slope * (moment - anchors[at]) + logs[at]);
  });
}

/// The frequency of [pitch] at each of [frames] samples.
Signal frequencyCurve(
  Pitch pitch,
  int frames,
  Generator random, {
  int sampleRate = musicSampleRate,
}) {
  final moments = signalFrom(frames, (i) => i / sampleRate);
  if (moments.isEmpty) return moments;
  final local = pitch.repeat > 0
      ? signalFrom(frames, (i) => moments[i] % pitch.repeat)
      : moments;
  final curve = glide(
    pitch.hz,
    local,
    pitch.glide > 0 ? pitch.glide : moments.last,
  );
  final jumps = pitch.jumpSemitones == 0
      ? null
      : random.uniforms(
          -pitch.jumpSemitones,
          pitch.jumpSemitones,
          wholeOf(moments.last / pitch.jumpEvery) + 1,
        );
  for (var i = 0; i < frames; i++) {
    if (pitch.arpAt > 0 && local[i] >= pitch.arpAt) curve[i] *= pitch.arpRatio;
    if (pitch.vibratoSemitones != 0) {
      final wobble = sin(2 * pi * pitch.vibratoHz * moments[i]);
      curve[i] *= semitoneRatio(pitch.vibratoSemitones * wobble);
    }
    if (jumps != null) {
      curve[i] *= semitoneRatio(jumps[moments[i] ~/ pitch.jumpEvery]);
    }
  }
  return curve;
}

/// A wave whose frequency is another one at each sample. It adds up the phase,
/// so a change of the frequency makes no click.
Signal phaseOscillator(
  Signal hz,
  Waveform waveform, {
  int sampleRate = musicSampleRate,
  double duty = 0.5,
}) {
  var phase = 0.0;
  return signalFrom(hz.length, (i) {
    if (i > 0) phase += hz[i - 1] / sampleRate;
    return waveshape(phase % 1.0, waveform, duty: duty);
  });
}

/// [signal] times a sine of [hz]: metal and robots. 0 leaves it as it is.
Signal ringModulate(
  Signal signal,
  double hz, {
  int sampleRate = musicSampleRate,
}) => signalFrom(
  signal.length,
  (i) => hz == 0 ? signal[i] : signal[i] * sin(2 * pi * hz * (i / sampleRate)),
);
