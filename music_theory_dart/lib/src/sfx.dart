import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/degrade.dart';
import 'package:music_theory/src/envelopes.dart';
import 'package:music_theory/src/noise.dart';
import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/sweep.dart';
import 'package:music_theory/src/synth.dart';

/// Samples in a second of a sound effect: a hit needs its high tones.
const int sfxSampleRate = 44100;

/// What a layer is made of.
enum Wave {
  /// One pure tone.
  sine(Waveform.sine),

  /// Soft: few overtones.
  triangle(Waveform.triangle),

  /// Hollow, or thin with a small duty.
  square(Waveform.square),

  /// Bright: every overtone.
  saw(Waveform.saw),

  /// White noise.
  noise(null),

  /// Pink noise.
  pink(null);

  const Wave(this.shape);

  /// The shape of a tone; noise has none.
  final Waveform? shape;
}

/// The source of a layer; [duty] is the high part of a square wave.
class Tone {
  /// Creates the source.
  const Tone(this.wave, {this.duty = 0.5, this.pitch = const Pitch()});

  /// Tone or noise.
  final Wave wave;

  /// The high part of a square wave, 0 to 1.
  final double duty;

  /// How the frequency moves.
  final Pitch pitch;
}

/// What is taken away from a layer; the cutoff glides through [hz] while the
/// layer lasts.
class Filter {
  /// Creates the filter; without a [kind] all passes.
  const Filter(this.kind, {this.hz = const [1000], this.resonance = flatQ});

  /// What passes.
  final FilterKind? kind;

  /// The cutoff.
  final List<double> hz;

  /// How sharp the cutoff is.
  final double resonance;
}

/// What makes a layer rough; 0 switches each part off.
class Grit {
  /// Creates it.
  const Grit({
    this.ringHz = 0,
    this.crushBits = 0,
    this.grainRate = 0,
    this.grainSeconds = 0.002,
  });

  /// The sine that the layer is multiplied with.
  final double ringHz;

  /// The steps of loudness, as a power of two.
  final double crushBits;

  /// How many grains there are in a second.
  final double grainRate;

  /// How long a grain is.
  final double grainSeconds;
}

/// One voice of a sound effect.
class Layer {
  /// Creates the voice.
  const Layer(
    this.tone,
    this.shape, {
    this.filter = const Filter(null),
    this.grit = const Grit(),
    this.gain = 1,
    this.delay = 0,
  });

  /// Its source.
  final Tone tone;

  /// Its volume over time.
  final Shape shape;

  /// What is taken away.
  final Filter filter;

  /// What makes it rough.
  final Grit grit;

  /// How loud it is.
  final double gain;

  /// Seconds until it starts.
  final double delay;

  /// Every field as plain data, for the manifest.
  Map<String, Object> toJson() => {
    'tone': {
      'wave': tone.wave.name,
      'duty': tone.duty,
      'pitch': tone.pitch.toJson(),
    },
    'shape': {
      'attack': shape.attack,
      'hold': shape.hold,
      'punch': shape.punch,
      'decay': shape.decay,
      'curve': shape.curve,
    },
    'filtering': {
      'kind': filter.kind?.name ?? 'none',
      'hz': filter.hz,
      'resonance': filter.resonance,
    },
    'grit': {
      'ring_hz': grit.ringHz,
      'crush_bits': grit.crushBits,
      'grain_rate': grit.grainRate,
      'grain_seconds': grit.grainSeconds,
    },
    'gain': gain,
    'delay': delay,
  };
}

/// A named sound effect.
class Sfx {
  /// Creates the sound effect.
  const Sfx(
    this.name,
    this.layers, {
    this.seed = 0,
    this.sampleRate = sfxSampleRate,
    this.peak = defaultPeak,
  });

  /// What it is called.
  final String name;

  /// All its voices.
  final List<Layer> layers;

  /// Which noise.
  final int seed;

  /// Samples in a second.
  final int sampleRate;

  /// How loud its loudest sample is.
  final double peak;

  /// The same sound effect at another sample rate.
  Sfx atRate(int sampleRate) =>
      Sfx(name, layers, seed: seed, sampleRate: sampleRate, peak: peak);

  /// Every field as plain data, for the manifest.
  Map<String, Object> toJson() => {
    'name': name,
    'layers': [for (final layer in layers) layer.toJson()],
    'seed': seed,
    'sample_rate': sampleRate,
    'peak': peak,
  };
}

Signal _source(Tone tone, int frames, Generator random, int sampleRate) {
  final shape = tone.wave.shape;
  if (shape == null) {
    return tone.wave == Wave.pink
        ? pink(frames, random)
        : white(frames, random);
  }
  final hz = frequencyCurve(tone.pitch, frames, random, sampleRate: sampleRate);
  final signal = phaseOscillator(
    hz,
    shape,
    sampleRate: sampleRate,
    duty: tone.duty,
  );
  if (shape != Waveform.square) return signal;
  // A thin square wave is low most of the time; this puts its middle at 0.
  final middle = 2 * tone.duty - 1;
  return signalFrom(frames, (i) => signal[i] - middle);
}

Signal _filtered(Signal signal, Filter filter, int sampleRate) {
  final kind = filter.kind;
  if (kind == null) return signal;
  final cutoff = glide(
    filter.hz,
    signalFrom(signal.length, (i) => i / sampleRate),
    signal.length / sampleRate,
  );
  return biquad(
    signal,
    kind,
    cutoff,
    q: filter.resonance,
    sampleRate: sampleRate,
  );
}

/// The sound of one voice, without its delay.
Signal renderLayer(
  Layer layer,
  Generator random, {
  int sampleRate = sfxSampleRate,
}) {
  final gain = layer.shape.gain(sampleRate: sampleRate);
  final frames = gain.length;
  final Layer(:tone, :grit, :filter) = layer;
  var signal = _source(tone, frames, random, sampleRate);
  if (grit.grainRate != 0) {
    final gate = grains(
      frames,
      grit.grainRate,
      grit.grainSeconds,
      random,
      sampleRate: sampleRate,
    );
    signal = times(signal, gate);
  }
  signal = ringModulate(signal, grit.ringHz, sampleRate: sampleRate);
  signal = _filtered(signal, filter, sampleRate);
  if (grit.crushBits != 0) signal = bitcrush(signal, grit.crushBits);
  return signalFrom(frames, (i) => layer.gain * signal[i] * gain[i]);
}

/// The finished sound; each voice has its own noise, made from the seed.
Signal renderSfx(Sfx sound) => normalize(
  mix([
    for (final (index, layer) in sound.layers.indexed)
      joined([
        Signal((layer.delay * sound.sampleRate).toInt()),
        renderLayer(
          layer,
          Generator([sound.seed, index]),
          sampleRate: sound.sampleRate,
        ),
      ]),
  ]),
  peak: sound.peak,
);
