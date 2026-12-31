import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';

// The icon generator (`~/src/testsAndMisc/python_pkg/app_icons`, `fit.py`)
// scales each glyph so that its furthest inked pixel is 340px from the centre
// of its ink box, on a canvas of 1024px, with that centre in the middle. This
// measures a committed foreground the same way, so a stale one or one edited by
// hand cannot drift back to another size. Only what the generator writes is
// read (8-bit RGBA, not interlaced); anything else fails with a message.
const int _canvas = 1024;
const int _inkRadius = 340; // app_icons style.INK_RADIUS
const double _radiusTolerance = _canvas * 0.01;
const double _centreTolerance = 2;
const int _inkAlpha = 127; // app_icons fit._INK_ALPHA: above this is ink
const List<int> _signature = [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10];
const String _fix =
    'regenerate it with ~/src/testsAndMisc/python_pkg/app_icons';

/// The PNG is not one that this check can measure.
class PngError extends FormatException {
  /// Creates the error; [message] follows the name of the file.
  const PngError(super.message);
}

/// The fields of IHDR, and all IDAT chunks as one.
(ByteData, Uint8List) _chunks(Uint8List data) {
  if (data.length < 8 ||
      Iterable<int>.generate(8).any((i) => data[i] != _signature[i])) {
    throw const PngError('is not a PNG');
  }
  final view = ByteData.sublistView(data);
  final idat = BytesBuilder(copy: false);
  ByteData? header;
  var at = 8;
  while (at + 8 <= data.length) {
    final size = view.getUint32(at);
    final kind = String.fromCharCodes(data, at + 4, at + 8);
    final body = Uint8List.sublistView(
      data,
      at + 8,
      min(at + 8 + size, data.length),
    );
    at += 12 + size;
    if (kind == 'IHDR') {
      if (body.length != 13) throw const PngError('has a broken IHDR chunk');
      header = ByteData.sublistView(body);
    } else if (kind == 'IDAT') {
      idat.add(body);
    } else if (kind == 'IEND') {
      break;
    }
  }
  if (header == null) throw const PngError('has no IHDR chunk');
  return (header, idat.takeBytes());
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final (pa, pb, pc) = ((p - a).abs(), (p - b).abs(), (p - c).abs());
  if (pa <= pb && pa <= pc) return a;
  return pb <= pc ? b : c;
}

/// Undoes the filter of one [row] of alpha bytes. Filters go byte by byte, one
/// pixel apart, so alpha depends on alpha only.
void _unfilter(int kind, Uint8List row, Uint8List prior) {
  if (kind > 4) throw PngError('has an invalid PNG filter type $kind');
  for (var i = 0; i < row.length; i++) {
    final left = i > 0 ? row[i - 1] : 0;
    row[i] += switch (kind) {
      0 => 0,
      1 => left,
      2 => prior[i],
      3 => (left + prior[i]) ~/ 2,
      _ => _paeth(left, prior[i], i > 0 ? prior[i - 1] : 0),
    };
  }
}

/// The alpha of a 1024x1024 8-bit RGBA PNG, one list per row.
List<Uint8List> _alphaRows(Uint8List data) {
  final (header, idat) = _chunks(data);
  final (width, height) = (header.getUint32(0), header.getUint32(4));
  if (width != _canvas || height != _canvas) {
    throw PngError(
      'is ${width}x$height; the family canvas is ${_canvas}x$_canvas',
    );
  }
  final [depth, colour, _, _, interlace] = Uint8List.sublistView(header, 8);
  if (depth != 8 || colour != 6 || interlace != 0) {
    throw PngError(
      'must be 8-bit RGBA, non-interlaced '
      '(bit depth $depth, colour type $colour, interlace $interlace)',
    );
  }
  final List<int> raw;
  try {
    raw = zlib.decode(idat);
  } on FormatException catch (error) {
    throw PngError('has corrupt image data: ${error.message}');
  }
  const stride = _canvas * 4 + 1;
  if (raw.length != stride * _canvas) {
    throw const PngError('has truncated image data');
  }
  final rows = <Uint8List>[];
  var prior = Uint8List(_canvas);
  for (var y = 0; y < _canvas; y++) {
    final row = Uint8List(_canvas);
    for (var x = 0; x < _canvas; x++) {
      row[x] = raw[y * stride + 4 + x * 4];
    }
    _unfilter(raw[y * stride], row, prior);
    rows.add(prior = row);
  }
  return rows;
}

double _hypot(double x, double y) => sqrt(x * x + y * y);

/// The radius and the centre of the ink, as app_icons `fit.ink_geometry`
/// measures them.
///
/// The furthest inked pixel of a row is its first or its last one, so only
/// these two count.
(double, double, double) inkGeometry(Uint8List data) {
  final spans = <(int, int, int)>[];
  for (final (y, row) in _alphaRows(data).indexed) {
    final first = row.indexWhere((alpha) => alpha > _inkAlpha);
    if (first < 0) continue;
    spans.add((y, first, row.lastIndexWhere((alpha) => alpha > _inkAlpha)));
  }
  if (spans.isEmpty) {
    throw const PngError('has no inked pixel (alpha > $_inkAlpha)');
  }
  final left = spans.map((span) => span.$2).reduce(min);
  final right = spans.map((span) => span.$3).reduce(max);
  final cx = (left + right + 1) / 2;
  final cy = (spans.first.$1 + spans.last.$1 + 1) / 2;
  var radius = 0.0;
  for (final (y, first, last) in spans) {
    for (final x in [first, last]) {
      radius = max(radius, _hypot(x + 0.5 - cx, y + 0.5 - cy));
    }
  }
  return (radius, cx, cy);
}

/// How the foreground at [path] (named [rel]) breaks the ink circle.
List<String> iconProblems(PythonPath path, String rel) {
  final double radius;
  final double cx;
  final double cy;
  try {
    (radius, cx, cy) = inkGeometry(File(path.text).readAsBytesSync());
  } on PngError catch (error) {
    return ['$rel ${error.message}'];
  } on FileSystemException catch (error) {
    return ['$rel is unreadable: ${error.osError?.message ?? error.message}'];
  }
  String one(double value) => value.toStringAsFixed(1);
  final off = _hypot(cx - _canvas / 2, cy - _canvas / 2);
  final far =
      '$rel: ink centre (${one(cx)}, ${one(cy)}) is ${one(off)}px from '
      '(${_canvas ~/ 2}, ${_canvas ~/ 2}); at most '
      '${_centreTolerance.toStringAsFixed(0)}px';
  final wrong =
      '$rel: ink radius ${one(radius)}px, the family circle is '
      '${_inkRadius}px ±${one(_radiusTolerance)}px: $_fix';
  return [
    if ((radius - _inkRadius).abs() > _radiusTolerance) wrong,
    if (off > _centreTolerance) far,
  ];
}
