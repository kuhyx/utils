import 'dart:math';
import 'dart:typed_data';

import 'package:music_theory/src/ziggurat.dart';

const int _mask32 = 0xffffffff;
const double _normalEdge = 3.6541528853610088;
const double _normalEdgeInverse = 0.27366123732975828;

int _times32(int a, int b) => (a * b) & _mask32;

/// numpy's `SeedSequence`: any numbers become 256 well mixed bits.
List<int> _seedWords(List<int> entropy) {
  final words = [
    for (final number in entropy) ...[
      number & _mask32,
      if (number >>> 32 != 0) number >>> 32,
    ],
  ];
  var hash = 0x43b0d7e5;
  int hashed(int value) {
    final mixed = value ^ hash;
    hash = _times32(hash, 0x931e8875);
    final product = _times32(mixed, hash);
    return product ^ (product >>> 16);
  }

  int mix(int x, int y) {
    final result =
        (_times32(0xca01f9dd, x) - _times32(0x4973f715, y)) & _mask32;
    return result ^ (result >>> 16);
  }

  final pool = [
    for (var i = 0; i < 4; i++) hashed(i < words.length ? words[i] : 0),
  ];
  for (var from = 0; from < 4; from++) {
    for (var to = 0; to < 4; to++) {
      if (from != to) pool[to] = mix(pool[to], hashed(pool[from]));
    }
  }
  for (final word in words.skip(4)) {
    for (var to = 0; to < 4; to++) {
      pool[to] = mix(pool[to], hashed(word));
    }
  }
  hash = 0x8b51f9dd;
  final state = [
    for (var i = 0; i < 8; i++)
      () {
        final mixed = pool[i % 4] ^ hash;
        hash = _times32(hash, 0x58f38ded);
        final product = _times32(mixed, hash);
        return product ^ (product >>> 16);
      }(),
  ];
  return [for (var i = 0; i < 8; i += 2) state[i] | (state[i + 1] << 32)];
}

/// The upper half of the product of two unsigned 64 bit numbers.
int _timesHigh(int a, int b) {
  final (aLow, aHigh) = (a & _mask32, a >>> 32);
  final (bLow, bHigh) = (b & _mask32, b >>> 32);
  final low = aLow * bLow;
  final one = aHigh * bLow + (low >>> 32);
  final two = aLow * bHigh + (one & _mask32);
  return aHigh * bHigh + (one >>> 32) + (two >>> 32);
}

bool _isBelow(int a, int b) => (a ^ (1 << 63)) < (b ^ (1 << 63));

/// numpy's `default_rng`, by hand: the same seed gives the same numbers, bit
/// for bit, so a piece rendered here is the piece that Python rendered.
class Generator {
  /// Creates the generator of a seed of one or more numbers.
  factory Generator(List<int> seed) {
    if (seed.any((number) => number < 0)) {
      throw const FormatException('expected non-negative integer');
    }
    final [stateHigh, stateLow, streamHigh, streamLow] = _seedWords(seed);
    return Generator._(
        (streamHigh << 1) | (streamLow >>> 63),
        streamLow << 1 | 1,
      )
      .._step()
      .._add(stateHigh, stateLow)
      .._step();
  }

  Generator._(this._streamHigh, this._streamLow);

  static const int _factorHigh = (0x2360ed05 << 32) | 0x1fc65da4;
  static const int _factorLow = (0x4385df64 << 32) | 0x9fccf645;

  final int _streamHigh;
  final int _streamLow;
  int _high = 0;
  int _low = 0;
  int? _half;

  void _add(int high, int low) {
    final sum = _low + low;
    _high += high + (_isBelow(sum, low) ? 1 : 0);
    _low = sum;
  }

  void _step() {
    _high =
        _timesHigh(_low, _factorLow) + _high * _factorLow + _low * _factorHigh;
    _low *= _factorLow;
    _add(_streamHigh, _streamLow);
  }

  int _next64() {
    _step();
    final value = _high ^ _low;
    final turn = _high >>> 58;
    return (value >>> turn) | (value << ((64 - turn) & 63));
  }

  int _next32() {
    if (_half case final int kept) {
      _half = null;
      return kept;
    }
    final both = _next64();
    _half = both >>> 32;
    return both & _mask32;
  }

  /// A number in [0, 1).
  double random() => (_next64() >>> 11) * (1.0 / 9007199254740992.0);

  /// A number in [low, high).
  double uniform(double low, double high) => low + (high - low) * random();

  /// [count] numbers in [low, high).
  Float64List uniforms(double low, double high, int count) {
    final found = Float64List(max(count, 0));
    for (var i = 0; i < found.length; i++) {
      found[i] = uniform(low, high);
    }
    return found;
  }

  /// A whole number from 0 up to, not with, [end]; [end] is at most 2^32.
  int below(int end) {
    if (end <= 1) return 0;
    var product = _next32() * end;
    if ((product & _mask32) < end) {
      final limit = (_mask32 - (end - 1)) % end;
      while ((product & _mask32) < limit) {
        product = _next32() * end;
      }
    }
    return product >>> 32;
  }

  /// One of [values].
  T choice<T>(List<T> values) => values[below(values.length)];

  /// A number from the bell curve around 0.
  double standardNormal() {
    while (true) {
      final bits = _next64();
      final layer = bits & 0xff;
      final isNegative = bits & 0x100 != 0;
      final steps = (bits >>> 9) & 0x000fffffffffffff;
      final width = steps * layerWidths[layer];
      final x = isNegative ? -width : width;
      if (steps < layerLimits[layer]) return x;
      if (layer == 0) return _tail(isNegative: (steps >>> 8) & 1 != 0);
      final (top, low) = (layerHeights[layer - 1], layerHeights[layer]);
      if ((top - low) * random() + low < exp(-0.5 * x * x)) return x;
    }
  }

  double _tail({required bool isNegative}) {
    while (true) {
      final x = -_normalEdgeInverse * _log1p(-random());
      final y = -_log1p(-random());
      if (y + y <= x * x) continue;
      return isNegative ? -(_normalEdge + x) : _normalEdge + x;
    }
  }

  /// How many events happen where [mean] are expected.
  int poisson(double mean) {
    if (mean < 0 || mean.isNaN) {
      throw const FormatException('lam < 0 or lam is NaN');
    }
    if (mean >= 10) return _poissonOfMany(mean);
    if (mean == 0) return 0;
    final limit = exp(-mean);
    var found = 0;
    for (var product = random(); product > limit; product *= random()) {
      found++;
    }
    return found;
  }

  /// Hörmann's transformed rejection (PTRS), as numpy has it.
  int _poissonOfMany(double mean) {
    final b = 0.931 + 2.53 * sqrt(mean);
    final a = -0.059 + 0.02483 * b;
    final inverseAlpha = 1.1239 + 1.1328 / (b - 3.4);
    final limit = 0.9277 - 3.6224 / (b - 2);
    while (true) {
      final u = random() - 0.5;
      final v = random();
      final us = 0.5 - u.abs();
      final k = ((2 * a / us + b) * u + mean + 0.43).floorToDouble();
      if (us >= 0.07 && v <= limit) return k.toInt();
      if (k < 0 || (us < 0.013 && v > us)) continue;
      if (log(v) + log(inverseAlpha) - log(a / (us * us) + b) <=
          -mean + k * log(mean) - _logGamma(k + 1)) {
        return k.toInt();
      }
    }
  }
}

double _log1p(double x) {
  final sum = 1 + x;
  return sum == 1 ? x : log(sum) * x / (sum - 1);
}

const List<double> _gammaTerms = [
  8.333333333333333e-02, -2.777777777777778e-03, 7.936507936507937e-04, //
  -5.952380952380952e-04, 8.417508417508418e-04, -1.917526917526918e-03,
  6.410256410256410e-03, -2.955065359477124e-02, 1.796443723688307e-01,
  -1.39243221690590e+00,
];

double _logGamma(double x) {
  if (x == 1 || x == 2) return 0;
  final up = x < 7 ? (7 - x).toInt() : 0;
  var at = x + up;
  final inverse = (1 / at) * (1 / at);
  final series = _gammaTerms.reversed.reduce(
    (sum, term) => sum * inverse + term,
  );
  var found =
      series / at + 0.5 * 1.8378770664093453 + (at - 0.5) * log(at) - at;
  for (var i = 0; i < up; i++) {
    found -= log(at - 1);
    at -= 1;
  }
  return found;
}
