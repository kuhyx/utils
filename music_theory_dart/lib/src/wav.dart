import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:music_theory/src/synth.dart';
import 'package:python_compat/python_compat.dart';

const int _headSize = 44;
const int _bytesPerSample = 2;
const int _mostBytes = 0xffffffff;
const double _fullScale = 32767;

/// The bytes of a WAV file: one channel of 16-bit samples.
Uint8List wavBytes(Signal signal, {int sampleRate = musicSampleRate}) {
  if (sampleRate <= 0 || sampleRate > _mostBytes ~/ _bytesPerSample) {
    throw const FormatException('bad frame rate');
  }
  final size = signal.length * _bytesPerSample;
  final bytes = Uint8List(_headSize + size);
  final data = ByteData.sublistView(bytes)
    ..setUint32(4, _headSize - 8 + size, Endian.little)
    ..setUint32(16, 16, Endian.little) // the size of the next six
    ..setUint16(20, 1, Endian.little) // plain samples
    ..setUint16(22, 1, Endian.little) // channels
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * _bytesPerSample, Endian.little)
    ..setUint16(32, _bytesPerSample, Endian.little)
    ..setUint16(34, 8 * _bytesPerSample, Endian.little)
    ..setUint32(40, size, Endian.little);
  bytes
    ..setAll(0, 'RIFF'.codeUnits)
    ..setAll(8, 'WAVEfmt '.codeUnits)
    ..setAll(36, 'data'.codeUnits);
  for (final (i, sample) in toInt16(signal).indexed) {
    data.setInt16(_headSize + i * _bytesPerSample, sample, Endian.little);
  }
  return bytes;
}

/// Writes [signal] to [path], makes the folders, and returns the sha256 of the
/// file.
String writeWav(
  String path,
  Signal signal, {
  int sampleRate = musicSampleRate,
}) {
  final bytes = wavBytes(signal, sampleRate: sampleRate);
  Directory(PythonPath(path).parent.text).createSync(recursive: true);
  File(path).writeAsBytesSync(bytes);
  return '${sha256.convert(bytes)}';
}

/// The samples of a WAV file and how many there are in a second.
({Signal signal, int sampleRate}) readWav(String path) {
  final bytes = File(path).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  bool says(int at, String word) =>
      at + 4 <= bytes.length && String.fromCharCodes(bytes, at, at + 4) == word;
  if (!says(0, 'RIFF') || !says(8, 'WAVE')) {
    throw FormatException('$path is not a WAV file');
  }
  int? rate;
  var at = 12;
  while (at + 8 <= bytes.length) {
    final size = data.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (says(at, 'fmt ') && body + 16 <= bytes.length) {
      final shape = [
        0,
        2,
        14,
      ].map((i) => data.getUint16(body + i, Endian.little));
      if (shape.join(' ') != '1 1 16') {
        throw FormatException('$path is not 16-bit mono');
      }
      rate = data.getUint32(body + 4, Endian.little);
    } else if (says(at, 'data') && rate != null) {
      final end = body + size < bytes.length ? body + size : bytes.length;
      final signal = signalFrom(
        (end - body) ~/ _bytesPerSample,
        (i) =>
            data.getInt16(body + i * _bytesPerSample, Endian.little) /
            _fullScale,
      );
      return (signal: signal, sampleRate: rate);
    }
    at = body + size + size % 2;
  }
  throw FormatException('$path is not a WAV file');
}

/// How long [signal] is.
double secondsOfSignal(Signal signal, {int sampleRate = musicSampleRate}) =>
    signal.length / sampleRate;

/// The command that plays a WAV file.
String playCommand(String path) => 'aplay -q $path';
