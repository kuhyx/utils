import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:unified_design_system/src/check.dart';

/// The colours for charts, from light to dark, as `DOCS-tokens.md` has them.
const Map<String, String> shippedRamp = {
  'cat-1': '#C57293',
  'cat-2': '#398FC0',
  'cat-3': '#C85A32',
  'cat-4': '#228736',
  'cat-5': '#8D58BB',
  'cat-6': '#686D2C',
};

/// Three numbers of a colour.
typedef Triple = (double, double, double);

/// How each kind of colour blindness mixes red, green and blue.
const Map<String, List<Triple>> _blindness = {
  'deuteranopia': [(0.625, 0.375, 0), (0.7, 0.3, 0), (0, 0.3, 0.7)],
  'protanopia': [(0.567, 0.433, 0), (0.558, 0.442, 0), (0, 0.242, 0.758)],
  'tritanopia': [(0.95, 0.05, 0), (0, 0.433, 0.567), (0, 0.475, 0.525)],
};

Triple _rgb(String colour) {
  double part(int at) =>
      int.parse(colour.substring(at, at + 2), radix: 16) / 255;
  return (part(1), part(3), part(5));
}

double _linear(double part) => part <= 0.04045
    ? part / 12.92
    : pow((part + 0.055) / 1.055, 2.4).toDouble();

Triple _light(String colour) {
  final (r, g, b) = _rgb(colour);
  return (_linear(r), _linear(g), _linear(b));
}

double _luminance(String colour) {
  final (r, g, b) = _light(colour);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// The contrast of WCAG between two colours.
double contrast(String a, String b) {
  final (one, two) = (_luminance(a), _luminance(b));
  return (max(one, two) + 0.05) / (min(one, two) + 0.05);
}

/// Lightness and the two colour axes of CIE Lab.
Triple labOf(String colour) {
  final (r, g, b) = _light(colour);
  double f(double t) =>
      t > 0.008856 ? pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047);
  final y = f(0.2126 * r + 0.7152 * g + 0.0722 * b);
  final z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883);
  return (116 * y - 16, 500 * (x - y), 200 * (y - z));
}

/// How far two colours are from each other (CIE76).
double distance(String a, String b) {
  final ((la, aa, ba), (lb, ab, bb)) = (labOf(a), labOf(b));
  return sqrt(pow(la - lb, 2) + pow(aa - ab, 2) + pow(ba - bb, 2));
}

/// The colour as a person with that kind of blindness sees it.
String simulated(String colour, String kind) {
  final (r, g, b) = _rgb(colour);
  String part(Triple row) {
    final (x, y, z) = row;
    final value = int.parse(pythonFixed((x * r + y * g + z * b) * 255, 0));
    return value.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  }

  return '#${_blindness[kind]!.map(part).join()}';
}

/// Colours that are far apart for every eye, readable on both themes, and in
/// the order of their lightness.
List<Check> checkRamp(Map<String, String> ramp) => [
  for (final kind in ['normal', ..._blindness.keys]) _apart(ramp, kind),
  _readable(ramp, '#211d1b', 'dark bg'),
  _readable(ramp, '#f6f4f3', 'light bg'),
  _ordered([for (final colour in ramp.values) labOf(colour).$1]),
];

Check _apart(Map<String, String> ramp, String kind) {
  const floor = 20.0;
  final seen = [
    for (final MapEntry(key: name, value: colour) in ramp.entries)
      (name, kind == 'normal' ? colour : simulated(colour, kind)),
  ];
  var (worst, pair) = (999.0, '/');
  for (final (at, (a, one)) in seen.indexed) {
    for (final (b, two) in seen.skip(at + 1)) {
      final far = distance(one, two);
      if (far < worst) (worst, pair) = (far, '$a/$b');
    }
  }
  final shown = pythonFixed(worst, 1).padLeft(5);
  return (
    ok: worst >= floor,
    why: '${kind.padRight(13)} worst pair $pair: dE=$shown (floor $floor)',
  );
}

Check _readable(Map<String, String> ramp, String ground, String label) {
  var (worst, who) = (99.0, '');
  for (final MapEntry(key: name, value: colour) in ramp.entries) {
    final found = contrast(colour, ground);
    if (found < worst) (worst, who) = (found, name);
  }
  final shown = pythonFixed(worst, 2);
  return (
    ok: worst >= 3,
    why: '${label.padRight(13)} worst $who: $shown:1 (floor 3.0)',
  );
}

Check _ordered(List<double> lightness) {
  bool each(bool Function(double a, double b) right) => [
    for (var at = 1; at < lightness.length; at++)
      right(lightness[at - 1], lightness[at]),
  ].every((good) => good);
  final shown = [for (final one in lightness) pythonFixed(one, 0)].join(' ');
  return (
    ok: each((a, b) => a > b) || each((a, b) => a < b),
    why: 'lightness     $shown',
  );
}

/// Checks the colours that are shipped; gives the exit code.
int runRampCheck({StringSink? out}) {
  final checks = checkRamp(shippedRamp);
  tell(checks, out ?? stdout);
  return summary(checks, out ?? stdout);
}
