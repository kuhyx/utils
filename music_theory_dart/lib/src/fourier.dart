import 'dart:math';
import 'dart:typed_data';

/// A spectrum: the real and the imaginary part of each frequency.
typedef Spectrum = ({Float64List real, Float64List imaginary});

Spectrum _zeros(int size) =>
    (real: Float64List(size), imaginary: Float64List(size));

void _swap(Float64List values, int i, int j) {
  final kept = values[i];
  values[i] = values[j];
  values[j] = kept;
}

/// The transform of a power of two, in place.
void _transformPower(Spectrum data) {
  final (:real, :imaginary) = data;
  final size = real.length;
  for (var i = 1, j = 0; i < size; i++) {
    var bit = size >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      _swap(real, i, j);
      _swap(imaginary, i, j);
    }
  }
  final half = size >> 1;
  final cosines = Float64List(half);
  final sines = Float64List(half);
  for (var i = 0; i < half; i++) {
    cosines[i] = cos(2 * pi * i / size);
    sines[i] = -sin(2 * pi * i / size);
  }
  for (var width = 1; width < size; width *= 2) {
    final stride = half ~/ width;
    for (var start = 0; start < size; start += 2 * width) {
      for (var i = 0; i < width; i++) {
        final (one, two) = (start + i, start + i + width);
        final (c, s) = (cosines[i * stride], sines[i * stride]);
        final x = real[two] * c - imaginary[two] * s;
        final y = real[two] * s + imaginary[two] * c;
        real[two] = real[one] - x;
        imaginary[two] = imaginary[one] - y;
        real[one] += x;
        imaginary[one] += y;
      }
    }
  }
}

/// The transform of any size: Bluestein makes it a product of three transforms
/// of a power of two.
Spectrum _transform(Spectrum data) {
  final size = data.real.length;
  if (size & (size - 1) == 0) {
    _transformPower(data);
    return data;
  }
  var wide = 1;
  while (wide < 2 * size) {
    wide *= 2;
  }
  final (real: chirpReal, imaginary: chirpImaginary) = _zeros(size);
  final signal = _zeros(wide);
  final filter = _zeros(wide);
  for (var i = 0; i < size; i++) {
    final angle = pi * (i * i % (2 * size)) / size;
    final (c, s) = (cos(angle), -sin(angle));
    chirpReal[i] = c;
    chirpImaginary[i] = s;
    final (x, y) = (data.real[i], data.imaginary[i]);
    signal.real[i] = x * c - y * s;
    signal.imaginary[i] = x * s + y * c;
    filter.real[i] = c;
    filter.imaginary[i] = -s;
    if (i > 0) {
      filter.real[wide - i] = c;
      filter.imaginary[wide - i] = -s;
    }
  }
  _transformPower(signal);
  _transformPower(filter);
  for (var i = 0; i < wide; i++) {
    final (a, b) = (signal.real[i], signal.imaginary[i]);
    final (c, d) = (filter.real[i], filter.imaginary[i]);
    signal.real[i] = a * c - b * d;
    // The other sign: the transform back is the transform of the mirror.
    signal.imaginary[i] = -(a * d + b * c);
  }
  _transformPower(signal);
  final found = _zeros(size);
  for (var i = 0; i < size; i++) {
    final (a, b) = (signal.real[i] / wide, -signal.imaginary[i] / wide);
    final (c, s) = (chirpReal[i], chirpImaginary[i]);
    found.real[i] = a * c - b * s;
    found.imaginary[i] = a * s + b * c;
  }
  return found;
}

/// The spectrum of a real [signal], from 0 up to half the sample rate.
Spectrum spectrumOf(Float64List signal) {
  final whole = _transform((
    real: Float64List.fromList(signal),
    imaginary: Float64List(signal.length),
  ));
  final bins = signal.length ~/ 2 + 1;
  return (
    real: Float64List.sublistView(whole.real, 0, bins),
    imaginary: Float64List.sublistView(whole.imaginary, 0, bins),
  );
}

/// The real signal of [frames] samples that has this [spectrum].
Float64List signalOf(Spectrum spectrum, int frames) {
  final (:real, :imaginary) = spectrum;
  final whole = _zeros(frames);
  // Each part is the mirror of its twin; the two at the ends are real. The
  // transform back is the transform of the mirror, so the sign turns.
  whole.real[0] = real[0];
  for (var i = 1; i <= frames ~/ 2; i++) {
    final isMiddle = 2 * i == frames;
    whole.real[i] = whole.real[frames - i] = real[i];
    whole.imaginary[i] = isMiddle ? 0 : -imaginary[i];
    if (!isMiddle) whole.imaginary[frames - i] = imaginary[i];
  }
  final found = _transform(whole).real;
  for (var i = 0; i < frames; i++) {
    found[i] /= frames;
  }
  return found;
}

/// The strength of every part of the spectrum of [signal].
Float64List strengths(Float64List signal) {
  final (:real, :imaginary) = spectrumOf(signal);
  return Float64List.fromList([
    for (final (i, x) in real.indexed)
      sqrt(x * x + imaginary[i] * imaginary[i]),
  ]);
}
