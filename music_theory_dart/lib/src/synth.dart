import 'dart:math';
import 'dart:typed_data';

import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// Sound as numbers from -1 to 1, one for each sample.
typedef Signal = Float64List;

/// The shapes that an oscillator can draw.
enum Waveform {
  /// One pure tone.
  sine,

  /// Soft: few overtones.
  triangle,

  /// Hollow: every second overtone.
  square,

  /// Bright: every overtone.
  saw;

  /// The shape called [name].
  static Waveform named(String name) =>
      choiceNamed(values, name, 'unknown waveform');
}

/// Samples in a second; enough for music beds.
const int musicSampleRate = 22050;

/// How loud the loudest sample of a finished sound is.
const double defaultPeak = 0.8;

const double _fullScale = 32767;

/// A volume curve: attack, decay and release in seconds, sustain as a level.
///
/// An attack of 10 ms sounds struck, one of 500 ms bowed. Without a release a
/// note ends in a click.
typedef Envelope = ({
  double attack,
  double decay,
  double sustain,
  double release,
});

/// The envelope of a note that names none.
const Envelope defaultEnvelope = (
  attack: 0.01,
  decay: 0.05,
  sustain: 0.8,
  release: 0.05,
);

/// Whole samples in [seconds], never below 0.
int framesIn(double seconds, int sampleRate) =>
    max(wholeOf(seconds * sampleRate), 0);

/// Python's `int(value)`.
int wholeOf(double value) => value.isFinite
    ? value.toInt()
    : throw FormatException(
        'cannot convert float ${pythonStrOf(value)} to integer',
      );

/// A signal of [frames] samples; [valueAt] gives each.
Signal signalFrom(int frames, double Function(int index) valueAt) {
  final found = Signal(max(frames, 0));
  for (var i = 0; i < found.length; i++) {
    found[i] = valueAt(i);
  }
  return found;
}

/// Two signals multiplied, sample by sample.
Signal times(Signal one, Signal other) =>
    signalFrom(one.length, (i) => one[i] * other[i]);

/// One signal after another.
Signal joined(List<Signal> parts) {
  final found = Signal(parts.fold(0, (sum, part) => sum + part.length));
  var at = 0;
  for (final part in parts) {
    found.setAll(at, part);
    at += part.length;
  }
  return found;
}

/// One waveform at one frequency, as loud as it goes.
Signal oscillator(
  double hz,
  double seconds, {
  Waveform waveform = Waveform.sine,
  int sampleRate = musicSampleRate,
}) => signalFrom(
  framesIn(seconds, sampleRate),
  (i) => waveshape(i / sampleRate * hz % 1.0, waveform),
);

/// The shape read at [phase], 0 to 1; [duty] is the high part of a square.
double waveshape(double phase, Waveform waveform, {double duty = 0.5}) {
  final saw = 2 * phase - 1;
  return switch (waveform) {
    Waveform.sine => sin(2 * pi * phase),
    Waveform.saw => saw,
    Waveform.triangle => 2 * saw.abs() - 1,
    Waveform.square => phase < duty ? 1 : -1,
  };
}

/// A sum of harmonics: the first amplitude is for [hz] itself, the next for
/// twice that, and so on.
Signal additive(
  double hz,
  double seconds,
  List<double> amplitudes, {
  int sampleRate = musicSampleRate,
}) {
  final total = Signal(framesIn(seconds, sampleRate));
  for (final (index, amplitude) in amplitudes.indexed) {
    final part = oscillator(hz * (index + 1), seconds, sampleRate: sampleRate);
    for (var i = 0; i < total.length; i++) {
      total[i] += amplitude * part[i];
    }
  }
  return total;
}

/// The volume at each sample of a note of [seconds].
///
/// The release is the end of the note, not more time after it, so notes can
/// follow each other without an overlap.
Signal adsr(
  Envelope envelope,
  double seconds, {
  int sampleRate = musicSampleRate,
}) {
  final frames = framesIn(seconds, sampleRate);
  final gain = Signal(frames);
  final attack = min((envelope.attack * sampleRate).toInt(), frames);
  final decay = min((envelope.decay * sampleRate).toInt(), frames - attack);
  final release = min(
    (envelope.release * sampleRate).toInt(),
    frames - attack - decay,
  );
  final sustain = envelope.sustain;
  for (var i = 0; i < attack; i++) {
    gain[i] = i * (1 / attack);
  }
  for (var i = 0; i < decay; i++) {
    gain[attack + i] = i * ((sustain - 1) / decay) + 1;
  }
  gain.fillRange(attack + decay, frames - release, sustain);
  for (var i = 0; i < release; i++) {
    gain[frames - release + i] = i * (-sustain / release) + sustain;
  }
  return gain;
}

/// The plainest filter that makes a bright sound darker: one pole.
Signal lowpass(
  Signal signal,
  double cutoffHz, {
  int sampleRate = musicSampleRate,
}) {
  if (cutoffHz <= 0) return Signal(signal.length);
  final alpha = 1 - exp(-2 * pi * cutoffHz / sampleRate);
  var state = 0.0;
  return signalFrom(signal.length, (i) => state += alpha * (signal[i] - state));
}

/// A frequency moved by [cents], 100 in a semitone.
double detune(double hz, double cents) => hz * pow(2.0, cents / 1200);

/// All signals at once; the longest sets the length.
Signal mix(List<Signal> signals) {
  final total = Signal(
    signals.fold(0, (longest, signal) => max(longest, signal.length)),
  );
  for (final signal in signals) {
    for (var i = 0; i < signal.length; i++) {
      total[i] += signal[i];
    }
  }
  return total;
}

/// The loudest sample, without its sign.
double peakOf(Signal signal) =>
    signal.fold(0, (loudest, sample) => max(loudest, sample.abs()));

/// The signal with its loudest sample at [peak]; silence stays silence.
Signal normalize(Signal signal, {double peak = defaultPeak}) {
  final loudest = peakOf(signal);
  final gain = loudest == 0 ? 1.0 : peak / loudest;
  return signalFrom(signal.length, (i) => signal[i] * gain);
}

/// The signal as 16-bit numbers; what is too loud is cut.
Int16List toInt16(Signal signal) {
  final found = Int16List(signal.length);
  for (var i = 0; i < found.length; i++) {
    found[i] = (signal[i].clamp(-1.0, 1.0) * _fullScale).toInt();
  }
  return found;
}
