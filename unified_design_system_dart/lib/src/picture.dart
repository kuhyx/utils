import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';

/// The paper of the palette, below every mark.
const String paper = '#F6F4F3';

/// A picture without see-through parts: three bytes for each pixel.
class Picture {
  /// [width] times [height] pixels of [paper].
  Picture(this.width, this.height) : bytes = Uint8List(width * height * 3) {
    for (var at = 0; at < bytes.length; at++) {
      bytes[at] = _paper[at % 3];
    }
  }

  /// Each part of each pixel as [value] says.
  factory Picture._made(
    int width,
    int height,
    int Function(int x, int y, int part) value,
  ) {
    final made = Picture(width, height);
    var at = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        for (var part = 0; part < 3; part++) {
          made.bytes[at++] = value(x, y, part);
        }
      }
    }
    return made;
  }

  static final List<int> _paper = [
    for (final at in [1, 3, 5])
      int.parse(paper.substring(at, at + 2), radix: 16),
  ];

  /// How many pixels are in a row.
  final int width;

  /// How many rows.
  final int height;

  /// Red, green and blue, row by row.
  final Uint8List bytes;

  /// Puts [other] over this one, with its corner at [left] and [top].
  void paste(Picture other, int left, int top) {
    for (var y = 0; y < other.height; y++) {
      final from = y * other.width * 3;
      bytes.setRange(
        ((top + y) * width + left) * 3,
        ((top + y) * width + left + other.width) * 3,
        other.bytes,
        from,
      );
    }
  }

  /// Each pixel as a square of [times] by [times].
  Picture enlarged(int times) => Picture._made(
    width * times,
    height * times,
    (x, y, part) => _at(x ~/ times, y ~/ times, part),
  );

  /// Each square of [times] by [times] as one pixel, first the rows and then
  /// the columns, as Pillow rounds.
  Picture reduced(int times) {
    int mean(int Function(int at) part) {
      var sum = times ~/ 2;
      for (var at = 0; at < times; at++) {
        sum += part(at);
      }
      return sum ~/ times;
    }

    final rows = Picture._made(
      width ~/ times,
      height,
      (x, y, part) => mean((at) => _at(x * times + at, y, part)),
    );
    return Picture._made(
      rows.width,
      height ~/ times,
      (x, y, part) => mean((at) => rows._at(x, y * times + at, part)),
    );
  }

  /// Pillow's `GaussianBlur(6)`: three box blurs along the rows, then three
  /// along the columns.
  Picture get blurred {
    var now = this;
    for (final (right, down) in const [(1, 0), (0, 1)]) {
      for (var pass = 0; pass < 3; pass++) {
        final from = now;
        now = Picture._made(
          width,
          height,
          (x, y, part) => _box(
            (step) => from._at(
              (x + right * step).clamp(0, width - 1),
              (y + down * step).clamp(0, height - 1),
              part,
            ),
          ),
        );
      }
    }
    return now;
  }

  // A box of 11 pixels and a part of the next one on each side; the weights
  // have 24 bits after the point.
  static const int _reach = 5;
  static const int _inside = 1407878;
  static const int _edge = ((1 << 24) - (2 * _reach + 1) * _inside) ~/ 2;

  static int _box(int Function(int step) part) {
    var sum = 0;
    for (var step = -_reach; step <= _reach; step++) {
      sum += part(step);
    }
    final edges = part(-_reach - 1) + part(_reach + 1);
    return (sum * _inside + edges * _edge + (1 << 23)) >> 24;
  }

  int _at(int x, int y, int part) => bytes[(y * width + x) * 3 + part];

  /// Writes it as PNG; a file with another ending is refused.
  void save(String path) {
    if (!path.toLowerCase().endsWith('.png')) {
      throw SourceMoved('cannot write $path: the name must end with .png');
    }
    File(path).writeAsBytesSync(
      image.encodePng(
        image.Image.fromBytes(
          width: width,
          height: height,
          bytes: bytes.buffer,
          numChannels: 3,
        ),
      ),
    );
  }
}

/// `rsvg-convert` does not take a drawing, or is not there.
class NotDrawn implements Exception {
  /// With the reason.
  const NotDrawn(this.message);

  /// Why.
  final String message;
}

/// Draws [svg] on paper, [size] pixels wide and high.
Future<Picture> drawn(String svg, int size) async {
  const program = 'rsvg-convert';
  final words = ['-w', '$size', '-h', '$size', '-f', 'png'];
  final Process process;
  try {
    process = await Process.start(program, words);
  } on ProcessException catch (error) {
    throw NotDrawn('$program does not start: ${error.message}');
  }
  final said = process.stderr.drain<void>();
  final read = process.stdout.expand((some) => some).toList();
  process.stdin.add(utf8.encode(svg));
  // It may stop before it has read all; its exit code says so.
  await process.stdin.close().catchError((_) {});
  final bytes = Uint8List.fromList(await read);
  await said;
  final code = await process.exitCode;
  if (code != 0) {
    throw NotDrawn(
      'Command ${pythonStrOf([program, ...words]).replaceAll('"', "'")} '
      'returned non-zero exit status $code.',
    );
  }
  return _onPaper(image.decodePng(bytes)!.convert(numChannels: 4));
}

/// Pillow's `alpha_composite` over paper.
Picture _onPaper(image.Image drawing) {
  final picture = Picture(drawing.width, drawing.height);
  final from = drawing.getBytes(order: image.ChannelOrder.rgba);
  for (var at = 0; at < drawing.width * drawing.height; at++) {
    final cover = from[at * 4 + 3];
    for (var part = 0; part < 3; part++) {
      final to = at * 3 + part;
      final mixed =
          (from[at * 4 + part] * cover + picture.bytes[to] * (255 - cover)) *
              128 +
          (128 << 7);
      picture.bytes[to] = (((mixed >> 8) + mixed) >> 8) >> 7;
    }
  }
  return picture;
}
