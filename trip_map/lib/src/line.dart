import 'dart:math';

import 'package:latlong2/latlong.dart';

// The digits of base64 for links: six bits a character, none of them special.
const _digits =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/// [points] as text for a link: the steps between them in 1/100000 of a
/// degree, five bits a character, the sixth says that more follow.
String writeLine(List<LatLng> points) {
  final text = StringBuffer();
  void write(int step) {
    var left = step < 0 ? -step * 2 - 1 : step * 2;
    while (left >= 32) {
      text.write(_digits[32 + left % 32]);
      left ~/= 32;
    }
    text.write(_digits[left]);
  }

  var latitude = 0;
  var longitude = 0;
  for (final point in points) {
    final north = (point.latitude * 100000).round();
    final east = (point.longitude * 100000).round();
    write(north - latitude);
    write(east - longitude);
    (latitude, longitude) = (north, east);
  }
  return '$text';
}

/// The points of a [writeLine], or null when [text] is none.
List<LatLng>? readLine(String text) {
  final steps = <int>[];
  var step = 0;
  var unit = 1;
  for (final character in text.split('')) {
    final digit = _digits.indexOf(character);
    // No step on Earth takes more than six characters.
    if (digit < 0 || unit > 1 << 25) return null;
    step += digit % 32 * unit;
    unit *= 32;
    if (digit >= 32) continue;
    steps.add(step.isOdd ? -(step + 1) ~/ 2 : step ~/ 2);
    (step, unit) = (0, 1);
  }
  if (unit > 1 || steps.length.isOdd) return null;
  final points = <LatLng>[];
  var latitude = 0;
  var longitude = 0;
  for (var i = 0; i < steps.length; i += 2) {
    latitude += steps[i];
    longitude += steps[i + 1];
    final point = LatLng(latitude / 100000, longitude / 100000);
    if (!point.isValid) return null;
    points.add(point);
  }
  return points;
}

/// [lines] with no more points than a small map can show, and at most [most]
/// of them in all as far as the ends of each line allow it.
List<List<LatLng>> simplify(List<List<LatLng>> lines, {int most = 500}) {
  final all = lines.expand((line) => line);
  if (all.isEmpty) return lines;
  final latitudes = all.map((point) => point.latitude);
  final longitudes = all.map((point) => point.longitude);
  final extent = max(
    latitudes.reduce(max) - latitudes.reduce(min),
    longitudes.reduce(max) - longitudes.reduce(min),
  );
  var tolerance = extent / 1000;
  while (true) {
    final short = [for (final line in lines) _thin(line, tolerance)];
    final count = short.fold(0, (sum, line) => sum + line.length);
    if (count <= most || tolerance > extent) return short;
    tolerance *= 2;
  }
}

// Douglas-Peucker: a point further than [tolerance] from the straight line
// stays and splits it. With a list of its own, as a long way is deep.
List<LatLng> _thin(List<LatLng> line, double tolerance) {
  if (line.length < 3) return line;
  final kept = {0, line.length - 1};
  final open = [(0, line.length - 1)];
  while (open.isNotEmpty) {
    final (first, last) = open.removeLast();
    var furthest = first;
    var distance = tolerance;
    for (var i = first + 1; i < last; i++) {
      final away = _away(line[i], line[first], line[last]);
      if (away > distance) (furthest, distance) = (i, away);
    }
    if (furthest == first) continue;
    kept.add(furthest);
    open
      ..add((first, furthest))
      ..add((furthest, last));
  }
  return [for (final i in kept.toList()..sort()) line[i]];
}

// How far [point] is from the way [from]-[to], in degrees of latitude.
double _away(LatLng point, LatLng from, LatLng to) {
  final narrow = cos(from.latitudeInRad);
  final x = (point.longitude - from.longitude) * narrow;
  final y = point.latitude - from.latitude;
  final east = (to.longitude - from.longitude) * narrow;
  final north = to.latitude - from.latitude;
  final length = east * east + north * north;
  final part = length == 0
      ? 0.0
      : ((x * east + y * north) / length).clamp(0.0, 1.0);
  return sqrt(pow(x - part * east, 2) + pow(y - part * north, 2));
}
