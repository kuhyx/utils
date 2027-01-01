import 'dart:math';

import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// Beats in a bar of 4/4.
const int beatsPerBar = 4;

/// A beat is a quarter note.
const int _quarter = 4;

/// What may stand at the bottom of a meter.
const List<int> meterDenominators = [2, 4, 8];

final RegExp _digits = RegExp(r'^[0-9]+$');

/// A drum hit fades out in so many seconds.
const double _fadeSeconds = 0.005;

/// The meter of a piece, such as 3/4.
class Meter {
  /// Checks and creates the meter.
  Meter(this.top, this.bottom) {
    if (top <= 0 || !meterDenominators.contains(bottom)) {
      throw FormatException(
        'unsupported meter $this; '
        'bottom must be one of ${tupleOf(meterDenominators)}',
      );
    }
  }

  /// Reads `6/8`.
  factory Meter.parse(String text) {
    final cut = text.indexOf('/');
    final parts = [
      for (final part in [
        if (cut >= 0) ...[text.substring(0, cut), text.substring(cut + 1)],
      ])
        if (_digits.hasMatch(part)) ?int.tryParse(part),
    ];
    if (parts case [final top, final bottom]) return Meter(top, bottom);
    throw FormatException('not a meter: ${pythonReprOf(text)}');
  }

  /// How many notes a bar holds.
  final int top;

  /// Which notes: 4 is a quarter.
  final int bottom;

  /// How many quarter notes a bar holds.
  double get beats => top * _quarter / bottom;

  @override
  String toString() => '$top/$bottom';
}

/// A drum is filtered noise that dies away in [decay] seconds.
enum DrumKind {
  /// Low.
  kick(FilterKind.lowpass, 160, 0.07),

  /// In the middle.
  snare(FilterKind.bandpass, 1800, 0.05),

  /// High and short.
  hat(FilterKind.highpass, 7000, 0.015);

  const DrumKind(this.filter, this.cutoff, this.decay);

  /// What of the noise is heard.
  final FilterKind filter;

  /// Where the filter cuts, in Hz.
  final double cutoff;

  /// Seconds until it is at a third of its volume.
  final double decay;
}

/// A drum on the grid of beats.
typedef DrumHit = ({
  DrumKind kind,
  double start,
  double beats,
  double velocity,
});

/// A note on the grid of beats.
class NoteEvent {
  /// Creates the note.
  const NoteEvent(
    this.midi,
    this.start,
    this.beats, {
    this.velocity = 1,
    this.waveform = Waveform.sine,
    this.envelope = defaultEnvelope,
    this.cents = 0,
  });

  /// Which note.
  final int midi;

  /// The beat on which it starts.
  final double start;

  /// How many beats it lasts.
  final double beats;

  /// How loud it is.
  final double velocity;

  /// Its sound.
  final Waveform waveform;

  /// Its volume over time.
  final Envelope envelope;

  /// How far it is out of tune.
  final double cents;
}

/// How long one beat lasts.
double beatSeconds(double tempo) {
  if (tempo <= 0) {
    throw FormatException('tempo must be positive, got ${pythonFloat(tempo)}');
  }
  return 60 / tempo;
}

/// How many samples [beats] last, cut to a whole number.
int loopFrames(
  double tempo,
  double beats, {
  int sampleRate = musicSampleRate,
}) => wholeOf(beats * beatSeconds(tempo) * sampleRate);

Signal _silence(double tempo, double beats, int sampleRate) {
  final frames = loopFrames(tempo, beats, sampleRate: sampleRate);
  if (frames >= 0) return Signal(frames);
  throw const FormatException('a piece cannot be shorter than nothing');
}

/// Adds [sound] to [total] from [start] on; what does not fit is cut, so a
/// loop ends on its bar.
void _addAt(Signal total, int start, Signal sound, [double velocity = 1]) {
  final end = min(start + sound.length, total.length);
  for (var i = start; i < end; i++) {
    total[i] += sound[i - start] * velocity;
  }
}

/// The sound of one note.
Signal renderNote(NoteEvent event, double tempo, int sampleRate) {
  final seconds = event.beats * beatSeconds(tempo);
  final tone = oscillator(
    detune(midiToHz(event.midi), event.cents),
    seconds,
    waveform: event.waveform,
    sampleRate: sampleRate,
  );
  return times(tone, adsr(event.envelope, seconds, sampleRate: sampleRate));
}

/// All [events] in one sound that lasts [beats].
Signal renderNotes(
  List<NoteEvent> events,
  double tempo,
  double beats, {
  int sampleRate = musicSampleRate,
}) {
  final total = _silence(tempo, beats, sampleRate);
  for (final event in events) {
    final start = loopFrames(tempo, event.start, sampleRate: sampleRate);
    if (start >= total.length) continue;
    _addAt(total, start, renderNote(event, tempo, sampleRate), event.velocity);
  }
  return total;
}

/// The sound of one drum, [frames] long.
Signal drumSample(
  DrumKind kind,
  int frames,
  Generator random, {
  int sampleRate = musicSampleRate,
}) {
  final hit = biquad(random.uniforms(-1, 1, frames), kind.filter, [
    kind.cutoff,
  ], sampleRate: sampleRate);
  for (var i = 0; i < frames; i++) {
    hit[i] *= exp(-(i / sampleRate) / kind.decay);
  }
  final fade = min(max((_fadeSeconds * sampleRate).toInt(), 1), frames);
  for (var i = 1; i < fade; i++) {
    hit[frames - fade + i] *= i == fade - 1 ? 0 : i * (-1 / (fade - 1)) + 1;
  }
  return normalize(hit, peak: 1);
}

/// All [hits] in one sound that lasts [beats]; each kind of drum has its own
/// noise, made from [seed].
Signal renderHits(
  List<DrumHit> hits,
  double tempo,
  double beats, {
  required List<int> seed,
  int sampleRate = musicSampleRate,
}) {
  final total = _silence(tempo, beats, sampleRate);
  final made = <(DrumKind, int), Signal>{};
  for (final (:kind, start: beat, beats: length, :velocity) in hits) {
    final start = loopFrames(tempo, beat, sampleRate: sampleRate);
    if (start >= total.length) continue;
    final frames = loopFrames(tempo, length, sampleRate: sampleRate);
    final sound = made[(kind, frames)] ??= drumSample(
      kind,
      frames,
      Generator([...seed, kind.index]),
      sampleRate: sampleRate,
    );
    _addAt(total, start, sound, velocity);
  }
  return total;
}

/// Notes one after another, each [beatsEach] long.
List<NoteEvent> sequence(
  List<int> midis,
  double beatsEach, {
  Waveform waveform = Waveform.sine,
  Envelope envelope = defaultEnvelope,
}) => [
  for (final (index, midi) in midis.indexed)
    NoteEvent(
      midi,
      index * beatsEach,
      beatsEach,
      waveform: waveform,
      envelope: envelope,
    ),
];

/// Notes at the same time; together they are as loud as one.
List<NoteEvent> stack(
  List<int> midis,
  double start,
  double beats, {
  Waveform waveform = Waveform.sine,
  Envelope envelope = defaultEnvelope,
}) => [
  for (final midi in midis)
    NoteEvent(
      midi,
      start,
      beats,
      velocity: 1 / midis.length,
      waveform: waveform,
      envelope: envelope,
    ),
];
