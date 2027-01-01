import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/envelopes.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sfx_layers.dart';
import 'package:music_theory/src/sfx_presets_a.dart';
import 'package:music_theory/src/sfx_presets_b.dart';
import 'package:music_theory/src/sweep.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

const double _movePeak = 0.6;

/// The tones of a struck metal bar, as parts of the lowest.
const List<double> _barPartials = [1, 2.76, 5.4];

const double _perfectHz = 1600;

/// The sounds of the moves: up is a reward, down is a failure.
final List<Sfx> moveSounds = [
  makeSfx('dodge', [
    whoosh(
      const [500, 2500, 700],
      const Shape(attack: 0.04, hold: 0.04, decay: 0.1),
      wave: Wave.pink,
    ),
  ], peak: _movePeak),
  makeSfx('parry_normal', [
    transient(highHz: 3000, gain: 0.7),
    const Layer(
      Tone(Wave.triangle, pitch: Pitch(hz: [900])),
      Shape(attack: 0.001, hold: 0.01, punch: 0.5, decay: 0.22, curve: 6),
      grit: Grit(ringHz: 370),
    ),
    const Layer(
      Tone(Wave.square, duty: 0.3, pitch: Pitch(hz: [1400])),
      Shape(attack: 0.001, hold: 0, decay: 0.12),
      grit: Grit(ringHz: 530),
      gain: 0.3,
    ),
  ], peak: _movePeak),
  makeSfx('parry_perfect', [
    transient(highHz: 4000, gain: 0.6),
    for (final (index, ratio) in _barPartials.indexed)
      chime(_perfectHz * ratio, 0.5, gain: 0.6 / (index + 1)),
    chime(_perfectHz * 1.5, 0.45, gain: 0.4, delay: 0.06),
    const Layer(
      Tone(Wave.square, duty: 0.25, pitch: Pitch(hz: [2000, 4000])),
      Shape(attack: 0.01, hold: 0.04, decay: 0.08),
      filter: Filter(FilterKind.lowpass, hz: [6000]),
      gain: 0.15,
    ),
  ]),
  makeSfx('fizzle', [
    const Layer(
      Tone(Wave.saw, pitch: Pitch(hz: [500, 90])),
      Shape(attack: 0.01, hold: 0.1, decay: 0.25),
      filter: Filter(FilterKind.lowpass, hz: [2500, 400]),
      grit: Grit(crushBits: 4),
    ),
    crackle(
      30,
      const Shape(attack: 0, hold: 0.15, decay: 0.15),
      const Filter(FilterKind.highpass),
      gain: 0.4,
    ),
  ], peak: _movePeak),
];

/// Every sound effect by its name.
final Map<String, Sfx> sfxPresets = {
  for (final group in [
    arcaneSounds,
    fireSounds,
    waterSounds,
    lightningSounds,
    earthSounds,
    windSounds,
    moveSounds,
  ])
    for (final sound in group) sound.name: sound,
};

/// The sound effect called [name].
Sfx sfxPreset(String name) =>
    sfxPresets[name] ??
    (throw FormatException(
      'unknown preset ${pythonReprOf(name)}; '
      'choose one of ${tupleOf([...sfxPresets.keys])}',
    ));
